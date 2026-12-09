## Headless end-to-end test of the Task Contract loop (offline persona engine).
## Run: godot --headless --path . --script res://tests/test_contract.gd [-- --only=life,smoke] [--jobs=N]
## --jobs: the tests run in N processes at once (default: the machine's cores), in batches
## balanced by each test's time in the last run (user://test_times.json); --jobs=1 runs them
## all here, one after another. Each test starts from seed(42) either way.
extends SceneTree

const Sim = preload("res://scripts/sim.gd")
const Persona = preload("res://scripts/persona_engine.gd")
const LLM = preload("res://scripts/llm_client.gd")
const D = preload("res://scripts/data.gd")
const MapGen = preload("res://scripts/mapgen.gd")
const Scenarios = preload("res://scripts/scenarios.gd")
const _Story = preload("res://scripts/story.gd")
const _NewGame = preload("res://scripts/new_game_ui.gd")
const E = preload("res://scripts/entities.gd")
const I18N = preload("res://scripts/i18n.gd")
const Cultures = preload("res://scripts/cultures.gd")
const SaveGame = preload("res://scripts/save_game.gd")
# Compile-check the UI scripts too (a parse error in any of them fails this test run).
const _Main = preload("res://scripts/main.gd")
const _HUD = preload("res://scripts/hud.gd")
const _World = preload("res://scripts/world_view.gd")
const Parallel = preload("res://tools/parallel.gd")
const Bench = preload("res://tools/bench.gd")
const TIMES_PATH := "user://test_times.json"

var failures := 0

## A runtime error stops _initialize() before it reaches quit(), and the tree would then idle
## on forever (a hung run, on CI until its timeout): the first frame after it ends the run as
## a failure instead.
var _finished := false

func _end(code := 0) -> void:
	_finished = true
	quit(code)

func _process(_delta: float) -> bool:
	if _finished: return false
	printerr("%s stopped before it finished (see the error above)" % get_script().resource_path)
	quit(1)
	return true
var _sims: Array = [] # every sim _new_sim() made: disposed after each test (they hold each other through `sim`)

func check(cond: bool, msg: String) -> void:
	if cond: print("  PASS ", msg)
	else:
		failures += 1
		print("  FAIL ", msg)

func test_lead_from_outpost() -> void:
	print("\n== Task Contracts set out from any of our settlements ==")
	var sim = _new_sim()
	for p in sim.predators: p.fled = true
	var site: Vector2 = sim.contracts.next_site()
	check(not D.home_side(site), "the first outpost lies across the river")
	var ld = sim.unit_by_name("Panshi")
	ld.pos = site + Vector2(20, 0)
	check(not sim.at_settlement(ld.pos), "before it is founded, someone there is away from our settlements")
	check(sim.contracts.available_helpers(-1, ld.pos).is_empty(), "and no one there can be drafted")
	var c := E.Contract.new()
	c.id = sim.uid(); c.kind = "settle"; c.status = "done"; c.site = site
	sim.contracts.list.append(c)
	var mate = sim.living().filter(func(u): return u != ld and u.role == "")[0]
	mate.pos = site + Vector2(-20, 10)
	check(sim.at_settlement(ld.pos) and sim.home_of(ld.pos) == site, "the outpost's land is one of ours")
	var hs: Array = sim.contracts.available_helpers(ld.id, ld.pos)
	check(hs == [mate], "the leader's crew comes from the outpost's land (%d)" % hs.size())
	check(sim.contracts.available_helpers(ld.id).size() > 1, "anyone at a settlement is free to join some contract")
	var terms := {"kind": "seek", "group": "food", "crew_size": 2}
	var ctx: Dictionary = sim.contracts.negotiation_ctx(ld, "Find something new", terms, true, "", {}, [], "seek")
	var san: Dictionary = sim.contracts.sanitize(Persona.propose(ctx)["blueprint"], terms, ld)
	check(san["ok"] and sim.contracts.base_of(san["blueprint"]) == site, "the plan sets out from the outpost")
	var near: Array = sim.contracts.seek_places("food", site)
	var dists: Array = near.map(func(pl): return pl["pos"].distance_to(site))
	var sorted_d: Array = dists.duplicate()
	sorted_d.sort()
	check(not near.is_empty() and dists == sorted_d and ctx["env"]["places_you_could_search"][0]["paces_away"] == roundi(dists[0]), "places to search are reckoned from the outpost")
	var rs: Dictionary = sim.contracts.sanitize({"tech": sim.evo.candidates()[0]}, {"kind": "research"}, ld)
	check(rs["ok"] and D.same_side(sim.contracts.plan_site(rs["blueprint"]), site), "wisdom is sought by the outpost's own fire")
	var junk: Dictionary = sim.contracts.sanitize({"base": [D.VILLAGE.x + 3333.0, 7.0], "tech": sim.evo.candidates()[0]}, {"kind": "research"}, ld)
	check(sim.contracts.base_of(junk["blueprint"]) == site, "an LLM can't choose the base")
	check(sim.contracts.base_of({"base": [1.0, 2.0]}) == D.VILLAGE and sim.contracts.base_of({"base": "x"}) == D.VILLAGE, "a base that isn't ours falls back to the village")
	var k = sim.contracts.create(san["blueprint"], ld, "Find something new")
	check(k.crew_ids.has(mate.id) and k.crew_ids.size() == 2, "the outpost's people set out together")

func _initialize() -> void:
	# Each test starts from its own fixed seed, so adding or changing one test never shifts
	# the random draws (and the outcome) of the tests after it.
	var all: Array = [test_personas, test_sanitize, test_full_contract, test_events, test_exploration, test_evolution, test_research_contract, test_translations, test_vice_slots, test_hardships, test_rivals, test_witness_memory, test_work_groups, test_diplomacy, test_war_and_trade, test_endgames, test_night_rest, test_burials, test_night_contracts, test_herd, test_finds, test_nature, test_settling, test_folk, test_mapgen, test_water, test_inventions, test_cultures, test_flood_deer, test_flood_walk, test_dry_beds, test_beds_in_reach, test_feat_details, test_help_and_carry, test_reactions, test_config, test_gm_operations, test_dilemma_config, test_improvements, test_layout, test_campfire_retires, test_audio, test_save_load, test_renovate_settlements, test_building_panel, test_walls, test_structures_config, test_ranks, test_seal, test_forecast, test_field_log, test_outpost_interrupts, test_autumn_decision, test_chief_ledger, test_nemesis, test_opening, test_contract_events, test_lookout_and_smokehouse, test_temple_and_longhouse, test_challenges, test_careers, test_last_stand_and_heritage, test_era3_buildings, test_hungry_sickness, test_policies, test_leaders_and_the_ways, test_crisis, test_director, test_names, test_lands, test_roads, test_trail_routing, test_bridges, test_discovery_odds, test_routine_matters, test_life, test_spend, test_indexes, test_set_aside, test_dispose, test_boundaries, test_day_parts, test_source_rules, test_unit_picture, test_night_renovation, test_teardown, test_regrowth, test_find_data, test_spare_hands, test_rest_at_nearest_fire, test_weigh, test_weigh_dangers, test_band_hunt, test_tiger_stalks, test_danger_adapts, test_gossip, test_conversation, test_back_to_the_kill, test_carcass_rots, test_worked_fields, test_need_rule, test_shifts, test_growth, test_tiers, test_freezing, test_city_path, test_outside_first, test_house_fire, test_depart_needs_who, test_strife, test_dilemma_spacing, test_director_bored, test_flood_homes, test_perf, test_weapons, test_lead_from_outpost, test_rival_growth, test_absorb_clan, test_society_model, test_food_ledger, test_society_alloc, test_tick_caches, test_scripts_compile, test_determinism, test_turn_threads, test_people_memo, test_smoke, test_tools_indoors, test_civic_work_indoors, test_walk_priced, test_store_room, test_threat_sizing, test_gather_spots, test_healing_service, test_cloth, test_order, test_standard, test_safety_training, test_build_price, test_wealth, test_cookhouse_and_pots, test_households_choice, test_storyteller, test_households_purses, test_walls_by_price, test_ventures, test_new_buildings, test_market, test_owned_goods, test_marketplace, test_home_ownership, test_merge_settlements, test_consequences, test_necessity, test_state_dilemmas, test_building_looks, test_war_band, test_battle_rules, test_battle_model, test_battle_melee, test_battle_command, test_battle_dynamics, test_battle_show, test_battle_dials, test_battle_wounds_and_packs, test_families, test_family_verbs, test_skills_fade, test_marriage, test_automated_mode]
	# --only=test_life,test_smoke (or a part of a name: --only=life) runs just those tests;
	# a worker (--worker=<file>) is given its batch by exact name (--tests=)
	var only: Array = []
	var exact: Array = []
	var worker := ""
	var jobs := Parallel.default_jobs()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only="): only = a.trim_prefix("--only=").split(",", false)
		elif a.begins_with("--tests="): exact = a.trim_prefix("--tests=").split(",", false)
		elif a.begins_with("--worker="): worker = a.trim_prefix("--worker=")
		elif a.begins_with("--jobs="): jobs = maxi(1, int(a.trim_prefix("--jobs=")))
	var chosen: Array = all.filter(func(t): return (only.is_empty() or only.any(func(o): return o in t.get_method())) and (exact.is_empty() or t.get_method() in exact))
	if chosen.is_empty() and (not only.is_empty() or not exact.is_empty()):
		printerr("No tests matched ", OS.get_cmdline_user_args())
		_end(1)
		return
	if worker == "":
		var listed: Array = all.map(func(t): return t.get_method())
		var unlisted: Array = get_script().get_script_method_list().map(func(m): return m["name"]).filter(func(n): return n.begins_with("test_") and not n in listed)
		check(unlisted.is_empty(), "every test_* function is in the list above (missing: %s)" % ", ".join(unlisted))
		if jobs > 1 and chosen.size() > 1:
			_run_parallel(chosen, jobs)
			return
	# A script error doesn't throw (the function just stops and the run goes on), so every
	# error the engine reports during a test fails it.
	var errs := ErrorCount.new()
	OS.add_logger(errs)
	var times := {}
	for t in chosen:
		seed(42)
		var before := errs.n
		errs.last = ""
		var t0 := Time.get_ticks_usec()
		t.call()
		for sm in _sims: sm.dispose() # (a test that forgot to free its sim leaks no more than one test's worth)
		_sims.clear()
		times[t.get_method()] = (Time.get_ticks_usec() - t0) / 1e6
		check(errs.n == before, "%s raised no engine error (%d: %s)" % [t.get_method(), errs.n - before, errs.last])
	OS.remove_logger(errs)
	if worker != "":
		var f := FileAccess.open(worker, FileAccess.WRITE)
		f.store_var({"failures": failures, "times": times})
		f.close()
		_end(1 if failures > 0 else 0)
		return
	_save_times(times)
	print("\n%s (%d failures)" % ["ALL PASSED" if failures == 0 else "FAILED", failures])
	_end(1 if failures > 0 else 0)

## Runs the chosen tests in batches, `jobs` processes at a time (tools/parallel.gd): the
## batches are balanced by each test's time in the last run, the slowest go first, and each
## batch's output is printed as it ends; the FAIL lines are gathered at the end.
func _run_parallel(chosen: Array, jobs: int) -> void:
	var t_start := Time.get_ticks_msec()
	var est := _load_times()
	var names: Array = chosen.map(func(t): return t.get_method())
	names.sort_custom(func(x, y): return float(est.get(x, 1.0)) > float(est.get(y, 1.0)) or (float(est.get(x, 1.0)) == float(est.get(y, 1.0)) and x < y))
	var n := mini(names.size(), jobs * 2) # (more batches than processes: a slow guess evens out)
	var batches: Array = []
	var load: Array = []
	for i in n:
		batches.append([])
		load.append(0.0)
	for name in names: # (the slowest test into the lightest batch)
		var lo := 0
		for i in n:
			if load[i] < load[lo]: lo = i
		batches[lo].append(name)
		load[lo] += float(est.get(name, 1.0))
	var dir := OS.get_user_data_dir().path_join("test_jobs/%d" % OS.get_process_id())
	DirAccess.make_dir_recursive_absolute(dir)
	var arg_lists: Array = []
	for i in n: arg_lists.append(["--worker=" + dir.path_join("batch_%d.bin" % i), "--tests=" + ",".join(batches[i])])
	var times := {}
	var fails: Array = []
	Parallel.run("res://tests/test_contract.gd", arg_lists, jobs, func(i: int, ok: bool, text: String):
		print("\n------ batch %d of %d: %s" % [i + 1, n, ", ".join(batches[i])])
		print(text.strip_edges())
		var script_errors := 0
		for line in text.split("\n", false):
			if line.strip_edges().begins_with("FAIL ") or "SCRIPT ERROR" in line: fails.append(line.strip_edges())
			if "SCRIPT ERROR" in line: script_errors += 1
		if script_errors > 0: # (a script that doesn't compile: its batch may still report no failure, so it counts here)
			failures += 1
			fails.append("FAIL batch %d (%s) printed %d script errors" % [i + 1, ", ".join(batches[i]), script_errors])
		var file: String = arg_lists[i][0].trim_prefix("--worker=")
		var f := FileAccess.open(file, FileAccess.READ)
		var res = f.get_var() if f else null
		if f: f.close()
		DirAccess.remove_absolute(file)
		if res is Dictionary:
			failures += int(res["failures"])
			times.merge(res["times"], true)
		if not res is Dictionary or (not ok and int(res["failures"]) == 0):
			failures += 1
			fails.append("FAIL batch %d (%s) ended without its result" % [i + 1, ", ".join(batches[i])]))
	DirAccess.remove_absolute(dir)
	_save_times(times)
	if not fails.is_empty():
		print("\n------ the failures:")
		for line in fails: print("  " + line)
	print("\n%s (%d failures; %d tests in %d processes, %d at a time, %.0f s)" % ["ALL PASSED" if failures == 0 else "FAILED", failures, names.size(), n, jobs, (Time.get_ticks_msec() - t_start) / 1000.0])
	_end(1 if failures > 0 else 0)

## Each test's time in seconds the last time it ran (name -> s).
func _load_times() -> Dictionary:
	if not FileAccess.file_exists(TIMES_PATH): return {}
	var d = JSON.parse_string(FileAccess.get_file_as_string(TIMES_PATH))
	return d if d is Dictionary else {}

func _save_times(times: Dictionary) -> void:
	if times.is_empty(): return
	var all := _load_times()
	all.merge(times, true)
	var f := FileAccess.open(TIMES_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(all, " ", true))
		f.close()

func _new_sim():
	var s = Sim.new()
	assert(s != null)
	s.hz.level = "off" # deterministic: the hardship tests switch challenges on themselves
	s.folk.festivals = false # (no festival events popping up mid-test)
	s.crisis.on = false # (no emergency mode either; test_crisis switches it on)
	s.director.on = false # (nor pacing: hardship tests roll their own; test_director switches it on)
	s.life.on = false # (nor everyday life: meals, idle acts, spirits, speech; test_life switches it on)
	s.ranks.gates = false # (nor rank gates on upgrades, bronze, taming, war leaders; test_ranks switches them on)
	s.challenges.on = false # (nor the council's challenges; test_challenges switches them on)
	s.careers.on = false # (nor careers taken up by themselves; test_careers switches them on)
	var ic: Dictionary = s.improve.C.duplicate(true)
	ic["planner"] = "steward" # (only a Steward plans, as the older tests expect; test_improvements checks the game's "anyone")
	s.improve.C = ic
	s.opening = false # (nor the opening's remembered find and first-day fever; test_opening switches it on)
	s.new_game()
	_sims.append(s)
	return s

## A point `off` from the river on the village's side, level with the village (+dy).
func _by_river(dy: float, off: float) -> Vector2:
	var c := D.nearest_river_point(D.VILLAGE + Vector2(0, dy))
	return c + (D.VILLAGE + Vector2(0, dy) - c).normalized() * off

func test_personas() -> void:
	print("\n== Personality-driven proposals ==")
	var sim = _new_sim()
	var plans := {}
	for nm in ["Panshi", "Alie", "Linghe"]:
		var u = sim.unit_by_name(nm)
		var ctx: Dictionary = sim.contracts.negotiation_ctx(u, "Found a new settlement on the frontier", {}, false)
		var r := Persona.propose(ctx)
		var san: Dictionary = sim.contracts.sanitize(r["blueprint"], ctx["terms"], u)
		plans[nm] = san["blueprint"]
		print("\n[%s] %s" % [nm, r["speech"]])
		print("   steps: ", san["blueprint"]["steps"].map(func(s): return sim.contracts.step_text(s)))
		check(san["ok"], "%s blueprint is valid" % nm)
	var first = func(p): return p["steps"].filter(func(s): return s["action"] == "build")[0]["structure"]
	check(first.call(plans["Panshi"]) == "palisade", "cautious Panshi builds the palisade first")
	check(not plans["Alie"]["steps"].any(func(s): return s.get("structure", "") == "palisade"), "belligerent Alie skips walls")
	check(plans["Linghe"]["steps"].any(func(s): return s["action"] == "ritual"), "mystic Linghe includes a ritual")

	# Negotiation: ask the cautious builder to skip walls -> pushback, keeps palisade
	var u = sim.unit_by_name("Panshi")
	var ctx: Dictionary = sim.contracts.negotiation_ctx(u, "Found a new settlement on the frontier", {}, false, "Forget the wall, make it bigger, 10 people", plans["Panshi"])
	var r := Persona.propose(ctx)
	print("\n[Panshi revises] ", r["speech"])
	check(r["blueprint"]["capacity_target"] == 10, "revision honored capacity 10")
	check(r["blueprint"]["steps"].any(func(s): return s.get("structure", "") == "palisade"), "Panshi pushes back and keeps the palisade")

func test_sanitize() -> void:
	print("\n== Sanitizing messy LLM output ==")
	var sim = _new_sim()
	var u = sim.unit_by_name("Alie")
	var raw = LLM.extract_json("Sure! ```json\n{\"speech\":\"Hah!\",\"blueprint\":{\"plan_id\":\"War Camp!!\",\"crew_size\":99,\"capacity_target\":\"8\",\"focus\":\"glory\",\"steps\":[{\"action\":\"build\",\"structure\":\"Wooden Palisade\"},{\"action\":\"build\",\"structure\":\"castle\"},{\"action\":\"dance\"},{\"action\":\"gather_wood\",\"target_amount\":9999},{\"action\":\"build\",\"structure\":\"longhouse\",\"count\":2}],\"abort_conditions\":[\"hp_below_25%\",\"meteor\"]}}\n```")
	check(raw is Dictionary, "extracted JSON from fenced, chatty content")
	var san: Dictionary = sim.contracts.sanitize(raw["blueprint"], {}, u)
	var bp: Dictionary = san["blueprint"]
	print("   ", JSON.stringify(bp))
	print("   notes: ", san["notes"])
	check(bp["plan_id"] == "war_camp", "plan_id normalized")
	check(bp["crew_size"] <= 5, "crew clamped")
	check(bp["capacity_target"] == 8, "string number parsed")
	check(bp["focus"] == "balanced", "unknown focus replaced")
	check(bp["steps"].size() == 3, "unknown actions/structures dropped")
	check(bp["steps"][0]["structure"] == "palisade" and bp["steps"][2]["structure"] == "large_hut", "aliases mapped")
	check(bp["steps"][1]["target_amount"] == 120, "amount clamped")
	check(bp["abort_conditions"] == ["enemy_attack", "hp_below_25%"], "aborts whitelisted, enemy_attack forced")

## The farthest land on the village's side of the water, along one of eight directions.
func _far_home_spot(dist: float) -> Vector2:
	for dir in [Vector2(-1, 1), Vector2(1, 1), Vector2(-1, -1), Vector2(1, -1), Vector2(1, 0), Vector2(0, 1), Vector2(-1, 0), Vector2(0, -1)]:
		var p: Vector2 = D.VILLAGE + dir.normalized() * dist
		if p.x > 50 and p.y > 50 and p.x < D.W - 50 and p.y < D.H - 50 and D.same_side(p, D.VILLAGE) and not D.is_water(p) and D.river_dist(p) > 150.0:
			return p
	return Vector2.INF

func test_weigh() -> void:
	print("\n== Weighing an errand: the way back to a fire in a cold that kills ==")
	var sim = _new_sim()
	sim.hz.level = "normal"
	var u = sim.unit_by_name("Panshi")
	u.traits = ["devout"] # (no trait that scales what they keep in hand)
	u.pos = D.VILLAGE + Vector2(30, 30)
	var winter: float = D.DAY_LEN * sim.hz.SEASON_DAYS * 3
	sim.time = D.DAY_LEN * 0.25 # (a summer morning)
	check(not sim.weigh.plan(u).has("segs"), "in summer nothing is weighed for the cold")
	sim.time = winter + D.DAY_LEN * 0.25 # (a winter morning)
	check(sim.hz.winter() and sim.weigh.plan(u).has("segs"), "in winter the cold is weighed")
	var far := _far_home_spot(1800.0)
	check(far != Vector2.INF, "found land far out on the village's side")
	if far == Vector2.INF: return
	var near: Vector2 = D.VILLAGE + (far - D.VILLAGE).normalized() * 300.0
	var day_near: Dictionary = sim.weigh.trip(u, near, 12.0)
	check(day_near["ok"], "a short walk on a winter morning is fine (%s)" % day_near)
	check(not sim.weigh.trip(u, far, 12.0)["ok"], "a long one that runs into the dark is not (%s)" % sim.weigh.trip(u, far, 12.0))
	sim.time = winter + D.DAY_LEN * 0.68 # (the same short walk just before dark)
	check(float(sim.weigh.trip(u, near, 12.0)["cold_hp"]) > float(day_near["cold_hp"]), "the same trip costs more when it runs into the night")
	sim.time = winter + D.DAY_LEN * 0.25
	# need: with the food gone people keep less in hand for food; temperament
	var full: float = sim.weigh.budget(u, "food")
	sim.stock["food"] = 0.0
	check(sim.weigh.budget(u, "food") > full and sim.weigh.budget(u, "wood") == full, "with the food gone, people risk more for food (not for wood)")
	sim.stock["food"] = 100.0
	u.traits = ["cautious"]
	check(sim.weigh.budget(u) < full, "the cautious keep more in hand")
	u.traits = ["devout"]
	# gathering: a far patch is left alone, a near one taken; nothing within a safe walk: given up
	for n in sim.nodes_of("food"): n.amount = 0
	var bush = sim.add_node("bush", "food", far, 30)
	var bank: int = D.region_at(D.VILLAGE)
	check(sim.find_node("food", D.VILLAGE, bank, 9000.0) == bush, "by distance alone, the far bush is found")
	check(sim.find_node("food", D.VILLAGE, bank, 9000.0, [], u) == null, "weighed, it is too far in winter")
	var near_bush = sim.add_node("bush", "food", near, 30)
	check(sim.find_node("food", D.VILLAGE, bank, 9000.0, [], u) == near_bush, "a near patch is taken instead")
	near_bush.amount = 0
	sim.assign_gather(u, "food", {"bank": bank, "area": u.home, "area_r": 9000.0})
	for i in 5: sim.update_unit(u, 0.05)
	check(u.job.is_empty() and sim.weigh.refused >= 1, "a gatherer gives up a trip they can't come back from (%s)" % u.act)
	check(sim.weigh.appraise(u.id, far.x, far.y)["ok"] == false and sim.weigh.appraise("x", 1, 2).is_empty() and sim.weigh.appraise(u.id, NAN, 0).is_empty(), "a game master can appraise a trip; junk gets {}")
	# the contract forecast names the cold
	sim.hz.set_weather("blizzard")
	var plan := {"kind": "seek", "abort_conditions": [], "base": [D.VILLAGE.x, D.VILLAGE.y], "site": [far.x, far.y]}
	var fc: Dictionary = sim.contracts.forecast(plan, u)
	check(fc["reasons"].any(func(r): return r["id"] == "cold"), "a far errand in a blizzard: the leader's forecast names the cold (%s)" % fc["words"])
	# the point of no return: out in a blizzard, they head back in time, not at a fixed 55%
	var out := _far_home_spot(1350.0)
	u.pos = out
	u.hp = u.max_hp
	sim.set_job(u, {})
	sim.weigh._cache_check.clear()
	var walk: float = sim.weigh.walk_to_warmth(out) / sim.unit_speed(u)
	check(sim.weigh.exposure(sim.weigh.cold_ahead(u), walk) > u.max_hp * 0.55, "(turning at 55%% of their health they would freeze on the way: %.0f s of walk)" % walk)
	var turned := false
	var t := 0.0
	while t < 120.0 and not u.dead and not sim.near_warmth(u):
		sim.time += 0.05
		t += 0.05
		sim.update_unit(u, 0.05)
		if u.job.get("type", "") == "warm" and not turned:
			turned = true
			check(u.hp > u.max_hp * 0.55, "they turn back while they still can (%.0f of %.0f hp)" % [u.hp, u.max_hp])
	check(turned and not u.dead and sim.near_warmth(u), "and reach the fire alive (%.0f hp after %.0f s)" % [u.hp, t])
	sim.hz.set_weather("clear")
	sim.time = D.DAY_LEN * 0.25
	check(not sim.contracts.forecast(plan, u)["reasons"].any(func(r): return r["id"] == "cold"), "in summer the forecast doesn't name the cold")
	var sm: Dictionary = sim.weigh.summary()
	check(sm.has("out_in_cold") and sm["refused_today"] >= 0 and sm["on"], "summary() for a game master")
	sim.dispose()

func test_weigh_dangers() -> void:
	print("\n== Weighing an errand: the flood, a tiger, the sick, envoys and traders ==")
	var sim = _new_sim()
	sim.time = D.DAY_LEN * 0.3 # (a summer day: no cold in it)
	var u = sim.unit_by_name("Panshi")
	var f: Dictionary = D.FORDS[0]
	var home_bank: Vector2 = f["a"] if D.same_side(f["a"], D.VILLAGE) else f["b"]
	var far_bank: Vector2 = f["b"] if home_bank == f["a"] else f["a"]
	var across: Vector2 = far_bank + (far_bank - home_bank).normalized() * 120.0
	# the flood: errands across or into the river don't fit, and nobody walks into it
	sim.nat.flood_left = 30.0
	u.pos = home_bank
	var plan: Dictionary = sim.weigh.plan(u)
	check(sim.weigh.why_not(plan, across) == "flood" and sim.weigh.why_not(plan, f["p"]) == "flood" and sim.weigh.fits(plan, D.VILLAGE), "in flood, the far side and the river itself are out of reach; home is not")
	check(sim.weigh.trip(u, across)["why"] == "flood", "the appraisal says why")
	for n in sim.nodes_of("wood"): n.amount = 0
	var tree = sim.add_node("tree", "wood", across, 40)
	check(sim.find_node("wood", u.pos, -1, 9000.0) == tree and sim.find_node("wood", u.pos, -1, 9000.0, [], u) == null, "a gatherer won't cross the flood for wood")
	sim.assign_move(u, across)
	for i in 100:
		sim.time += 0.05
		sim.update_unit(u, 0.05)
	check(not D.in_river(u.pos) and D.same_side(u.pos, D.VILLAGE), "someone sent across waits on the bank (at %s)" % u.pos)
	sim.nat.flood_left = 0.0
	for i in 400:
		sim.time += 0.05
		sim.update_unit(u, 0.05)
	check(not D.same_side(u.pos, D.VILLAGE), "and crosses once the flood is over")
	# aid: nobody runs into the flood to tend the hurt
	var v = sim.unit_by_name("Alie")
	var helper = sim.unit_by_name("Linghe")
	sim.nat.flood_left = 30.0
	v.pos = f["p"]
	v.hp = v.max_hp * 0.5
	helper.pos = home_bank + (home_bank - far_bank).normalized() * 60.0
	var hurt_r: Dictionary = sim.react.responses("hurt")[0]
	check(not sim.react.start_aid(hurt_r, helper, {"victim": v}), "nobody runs into the flood to tend someone in it")
	v.pos = home_bank + (home_bank - far_bank).normalized() * 30.0
	check(sim.react.start_aid(hurt_r, helper, {"victim": v}), "on the bank they do")
	sim.set_job(helper, {})
	sim.nat.flood_left = 0.0
	# a tiger: nobody goes near it alone, nor runs to tend someone beside it
	var tiger = sim.spawn_predator(D.VILLAGE + Vector2(-400, 200))
	tiger.kind = "tiger"
	tiger.hp = 100.0
	sim.reveal(tiger.pos, 200.0) # (a beast seen: one in the fog nobody knows of)
	u.pos = D.VILLAGE
	for n in sim.nodes_of("food"): n.amount = 0
	var bush = sim.add_node("bush", "food", tiger.pos + Vector2(60, 0), 30)
	check(sim.find_node("food", D.VILLAGE, -1, 9000.0) == bush and sim.find_node("food", D.VILLAGE, -1, 9000.0, [], u) == null, "nobody gathers beside a hunting tiger")
	v.pos = tiger.pos + Vector2(30, 0)
	check(sim.weigh.danger_at(v.pos) == "beast" and not sim.react.start_aid(hurt_r, helper, {"victim": v}), "nor runs to tend someone beside it")
	tiger.dead = true
	sim.predators.erase(tiger)
	v.hp = v.max_hp
	# the Steward lets the sick and the badly hurt rest
	sim.vice["steward"] = -1
	check(sim.appoint(u, "steward"), "Panshi becomes Steward")
	for o in sim.living(): sim.set_job(o, {})
	var sick = sim.unit_by_name("Alie")
	sick.pos = sick.home
	sick.sick = 20.0
	helper.pos = helper.home
	helper.hp = helper.max_hp * 0.3
	for n in sim.nodes_of("food"): n.amount = 30
	sim.vice_timer = 0.0
	sim._update_vice(0.1)
	check(sick.job.is_empty() and helper.job.is_empty(), "the Steward leaves the sick and the badly hurt to rest")
	check(sim.living().any(func(o): return o != u and o != sick and o != helper and not o.job.is_empty()), "and puts the others to work")
	# but in a famine, rest cures no hunger: the weak from it go for food too
	for o in sim.living(): sim.set_job(o, {})
	var food0: float = sim.stock["food"]
	sim.stock["food"] = 0.0
	helper.hunger = 5.0
	sick.hunger = 5.0
	sim.vice_timer = 0.0
	sim._update_vice(0.1)
	check(not helper.job.is_empty() and sick.job.is_empty(), "in a famine the weak from hunger are sent for food; the sick still rest (%s)" % helper.job.get("type", ""))
	sim.stock["food"] = food0
	helper.hunger = 80.0
	sick.hunger = 80.0
	sick.sick = 0.0
	helper.hp = helper.max_hp
	# envoys and traders: not on a journey they can't come back from; a trader turns back from a clan turned hostile
	var id: String = sim.rivals.clans.keys()[0]
	sim.rivals.clans[id]["met"] = true
	sim.rivals.clans[id]["relation"] = 10.0
	var envoy = sim.unit_by_name("Linghe")
	sim.set_job(envoy, {})
	envoy.pos = D.VILLAGE
	check(sim.rivals.envoy_block(envoy, id) == "", "an envoy may go in summer")
	sim.hz.level = "normal"
	sim.time = D.DAY_LEN * sim.hz.SEASON_DAYS * 3 + D.DAY_LEN * 0.25
	sim.hz.set_weather("blizzard")
	var far_clan: bool = sim.rivals.parley_spot(id).distance_to(D.VILLAGE) > 1200.0
	if far_clan:
		check(sim.rivals.envoy_block(envoy, id) == "Too far in this cold" and sim.folk.trade_block(envoy, id) == "Too far in this cold", "not to a far clan in a blizzard")
	sim.hz.set_weather("clear")
	sim.hz.level = "off"
	sim.time = D.DAY_LEN * 0.3
	sim.rivals.clans[id]["relation"] = 10.0
	if sim.folk.trade_block(envoy, id) == "":
		sim.stock["wood"] = 100.0
		check(sim.folk.send_trader(envoy, id, "wood", 10) == "", "a trader sets out")
		var wood: float = sim.stock["wood"]
		sim.rivals.clans[id]["relation"] = -100.0
		sim.update_unit(envoy, 0.05)
		check(envoy.job.get("phase", "") == "back", "the clan turns hostile: the trader turns back")
		envoy.pos = envoy.home
		sim.update_unit(envoy, 0.05)
		check(sim.stock["wood"] >= wood + 10.0 and envoy.role == "", "with the goods (wood %d -> %d)" % [wood, sim.stock["wood"]])
	sim.dispose()

func test_rest_at_nearest_fire() -> void:
	print("\n== A wounded leader rests at the nearest fire, not back at the village ==")
	var sim = _new_sim()
	var u = sim.unit_by_name("Panshi")
	var ctx: Dictionary = sim.contracts.negotiation_ctx(u, "Found a new settlement on the frontier", {}, false)
	var san: Dictionary = sim.contracts.sanitize(Persona.propose(ctx)["blueprint"], {}, u)
	var c = sim.contracts.create(san["blueprint"], u, "Found a new settlement on the frontier")
	var far := Vector2.INF
	for dir in [Vector2(-1, 1), Vector2(1, 1), Vector2(-1, -1), Vector2(1, -1), Vector2(1, 0), Vector2(0, 1), Vector2(-1, 0), Vector2(0, -1)]:
		var p: Vector2 = D.VILLAGE + dir.normalized() * 600.0
		if p.x > 50 and p.y > 50 and p.x < D.W - 50 and p.y < D.H - 50 and D.same_side(p, D.VILLAGE) and not D.is_water(p) and D.river_dist(p) > 200.0:
			far = p
			break
	check(far != Vector2.INF, "found a spot far from the village on the home side")
	if far == Vector2.INF: return
	u.pos = far
	var fire = sim.add_structure("bonfire", far + Vector2(60, 0), true)
	c.abort_reason = "leader_wounded"
	sim.contracts.resolve(c, "rest")
	var to: Vector2 = u.job.get("to", Vector2.INF)
	check(u.id in c.resting_ids and to.distance_to(fire.pos) < 90.0, "the leader heads for the fire beside them (to %s, fire %s)" % [to, fire.pos])
	u.job = {}
	u.pos = to
	sim.contracts._manage_wounded(c)
	check(u.job.is_empty(), "and stays there to heal instead of walking on to the village")

func test_full_contract() -> void:
	print("\n== Full contract lifecycle (Panshi, offline) ==")
	var sim = _new_sim()
	var u = sim.unit_by_name("Panshi")
	var llm_calls := 1 # Phase 1 negotiation
	var ctx: Dictionary = sim.contracts.negotiation_ctx(u, "Found a new settlement on the frontier", {}, false)
	var r := Persona.propose(ctx)
	var san: Dictionary = sim.contracts.sanitize(r["blueprint"], {}, u)
	var c = sim.contracts.create(san["blueprint"], u, "Found a new settlement on the frontier")
	var interrupts := []
	sim.contract_interrupted.connect(func(cc): interrupts.append(cc.abort_reason))
	sim.event_fired.connect(func(id): pass)
	var t := 0.0
	var dt := 0.05
	var calls_during_exec := 0
	while t < 1800 and sim.contracts.is_running(c):
		if sim.paused:
			if sim.pending_event != "":
				sim.resolve_event(sim.pending_event, 0)
			elif c.status == "interrupted":
				llm_calls += 1 # Phase 4 emergency awakening
				var e := Persona.emergency(sim.contracts.emergency_ctx(c))
				print("   [t=%ds, %d%%] EMERGENCY (%s): %s" % [t, roundi(c.progress * 100), c.abort_reason, e["speech"]])
				print("      options: ", e["options"].map(func(o): return o["effect"]))
				var eff: String = "reinforce" if c.abort_reason == "enemy_attack" else e["options"][0]["effect"]
				sim.contracts.resolve(c, eff)
			sim.paused = false
		sim.tick(dt)
		t += dt
	print("   finished at t=%ds status=%s progress=%d%% interruptions=%d" % [t, c.status, roundi(c.progress * 100), c.interruptions])
	print("   contract log: ", c.events)
	check(c.status == "done", "contract completed")
	check(c.ambushed and interrupts.has("enemy_attack"), "mid-task ambush triggered an emergency awakening")
	check(llm_calls == 1 + c.interruptions, "LLM only at negotiation + interruptions (%d calls total)" % llm_calls)
	var built: int = sim.structures.filter(func(s): return s.owner == "contract:%d" % c.id and s.built).size()
	check(built >= 3, "%d outpost structures built" % built)
	print("   Panshi memory: ", u.memory.map(func(m): return m["text"]))
	check(u.memory.any(func(m): return "founding" in m["text"]), "contract archived in leader's memory")
	check(u.lv("craft") > 4 or u.skills["craft"]["xp"] > 0, "leader gained crafting XP (Lv.%d, %d xp)" % [u.lv("craft"), u.skills["craft"]["xp"]])
	check(sim.pop_cap() > 12, "pop cap increased to %d" % sim.pop_cap())
	check(sim.settlement_name(c.site) == "%s's Outpost" % u.name and not "_" in sim.settlement_name(c.site), "the settlement is called by a name, not its plan id (%s)" % sim.settlement_name(c.site))

func test_events() -> void:
	print("\n== Milestone events ==")
	var sim = _new_sim()
	sim.stock["wood"] = 50
	var d: Dictionary = sim.event_def("flood")
	check(d["options"][0]["enabled"], "Ark Plan affordable")
	var r: Dictionary = sim.resolve_event("flood", 0)
	check(sim.stock["wood"] == 10, "Ark plan cost 40 wood")
	r = sim.resolve_event("chosen", 2)
	check(sim.unit_by_name("Chiyou") != null, "Chosen One spawned: " + r["text"])
	sim.stock["lore"] = 100
	check(sim.research("fire") == "", "research Friction Fire")
	check(sim.research("bronze") != "", "bronze blocked by prereqs")

func test_exploration() -> void:
	print("\n== Exploration / fog of war ==")
	var sim = _new_sim()
	sim.scripted_ambush = false
	check(sim.is_explored(D.VILLAGE) and sim.is_visible(D.VILLAGE), "village starts explored and in sight")
	check(not sim.is_explored(Vector2(D.W - 100, 100)), "far corner starts hidden")
	var start: float = sim.explored_pct()
	check(start < 15, "only the home area is known at start (%d%%)" % start)
	var u = sim.unit_by_name("Shan")
	sim.assign_explore(u)
	var lore0: float = sim.stock["lore"]
	var t := 0.0
	var day_pct := 0.0
	while t < D.DAY_LEN * 2.0: # (a scout's first day may cross empty land: where the nearest unknown lies depends on the seed's game)
		sim.tick(0.05)
		if sim.paused:
			if sim.pending_event != "": sim.resolve_event(sim.pending_event, 2)
			sim.paused = false
		t += 0.05
		if day_pct == 0.0 and t >= D.DAY_LEN: day_pct = sim.explored_pct()
		if t >= D.DAY_LEN and sim.landmarks.any(func(l): return l["found"]): break
	var found: Array = sim.landmarks.filter(func(l): return l["found"])
	print("   after %.1f days: explored %d%%, found %s" % [t / D.DAY_LEN, sim.explored_pct(), found.map(func(l): return l["name"])])
	check(day_pct > start + 5, "a scout pushes the map open in a day (%d%%)" % day_pct)
	check(not found.is_empty(), "scouting discovers landmarks")
	check(sim.stock["lore"] > lore0, "discoveries pay out")
	check(u.memory.any(func(m): return "found" in m["text"]), "discovery archived in the scout's memory")
	check(u.job.get("type", "") == "explore" or u.dead or u.job.get("flee", false), "scout keeps exploring until recalled")

	var fog_test = _new_sim()
	var huts := [fog_test.add_structure("hut", D.VILLAGE + Vector2(300, 0), true), fog_test.add_structure("hut", D.VILLAGE + Vector2(320, 0), true)]
	for pass_id in 3:
		if pass_id == 1: huts[0].pos += Vector2(700, 100)
		if pass_id == 2: fog_test.demolish(huts[1].id)
		fog_test.visible.fill(0)
		fog_test.explored.fill(0)
		fog_test.explored_cells = 0
		fog_test._reveal_buildings()
		var visible_union: PackedByteArray = fog_test.visible.duplicate()
		var count_union: int = fog_test.explored_cells
		fog_test.visible.fill(0)
		fog_test.explored.fill(0)
		fog_test.explored_cells = 0
		for building in fog_test.our_built():
			fog_test.reveal(building.pos, float(D.STRUCTURES[building.type].get("sight", D.SIGHT_STRUCT)))
		check(visible_union == fog_test.visible and count_union == fog_test.explored_cells, "combined building sight matches individual sources after change %d" % pass_id)

func _run(sim, secs: float) -> void:
	var t := 0.0
	while t < secs:
		sim.tick(0.05)
		if sim.paused:
			if sim.pending_event != "": sim.resolve_event(sim.pending_event, 0)
			for c in sim.contracts.list:
				if c.status == "interrupted": sim.contracts.resolve(c, sim.contracts.allowed_effects(c)[0])
			sim.paused = false
		t += 0.05

func test_evolution() -> void:
	print("\n== Evolution: practice, inventors, oral tradition, culture, eras ==")
	var sim = _new_sim()
	sim.scripted_ambush = false
	var evo = sim.evo
	# practice: woodcutters work out Polished Stone Tools by themselves
	for nm in ["Bai", "Shan", "Tuo", "Mo'er"]: sim.assign_gather(sim.unit_by_name(nm), "wood")
	var t := 0.0
	while t < 600 and not sim.has_tech("tools"):
		_run(sim, 1.0)
		t += 1.0
	print("   tools after %ds of chopping, inventor: %s" % [t, evo.inventors.get("tools", "-")])
	check(sim.has_tech("tools"), "chopping wood leads to Polished Stone Tools by practice")
	var inv = sim.unit_by_name(evo.inventors.get("tools", ""))
	check(inv != null and inv.memory.any(func(m): return "invented Polished Stone Tools" in m["text"]), "the inventor remembers the breakthrough")
	# stone: only quarryable with tools
	var q = sim.unit_by_name("Yan")
	sim.assign_gather(q, "stone")
	_run(sim, 60)
	print("   stone after a minute of quarrying: %d" % sim.stock["stone"])
	check(sim.stock["stone"] > 0, "stone tools open up quarrying")
	# lore cost shrinks with practice
	check(evo.lore_cost("hide") <= 20, "practice makes teaching cheaper (hide: %d lore)" % evo.lore_cost("hide"))
	# oral tradition: kill everyone who knows a tech
	sim.stock["lore"] = 500
	check(sim.research("hide") == "", "teach Hide Tailoring with lore")
	for u in evo.keepers("hide"): sim.kill_unit(u, null)
	check(not sim.has_tech("hide"), "oral tradition: Hide Tailoring died with its last keeper")
	check(evo.insight_frac("hide") > 0.3, "...but is half-remembered (%d%%)" % roundi(evo.insight_frac("hide") * 100))

	# culture -> tradition
	var sim2 = _new_sim()
	for i in 5: sim2.evo.drift("spiritual", 8.0)
	sim2.evo.update(2.1)
	check(sim2.evo.has_trad("ancestor_rites"), "a spiritual tribe adopts Ancestor Rites")
	check("spiritual" in sim2.evo.culture_summary(), "culture summary: %s" % sim2.evo.culture_summary())
	# era transition + dilemma + renovation
	sim2.stock["lore"] = 500
	sim2.stock["wood"] = 300
	sim2.research("fire")
	sim2.research("pottery")
	check(sim2.evo.era == 2, "first Era-2 tech starts the Tribe & Agrarian Era")
	sim2.check_events()
	check(sim2.pending_event == "era2", "the new age opens a culture-defining dilemma")
	var d: Dictionary = sim2.event_def("era2")
	print("   ", d["text"])
	var settled0: float = sim2.evo.culture["settled"]
	sim2.resolve_event("era2", 0)
	check(sim2.evo.culture["settled"] > settled0, "'Put down roots' settles the tribe")
	var old: Array = sim2.outdated()
	check(old.size() >= 4, "old hide tents are now outdated (%d)" % old.size())
	check(sim2.renovate([]) == "", "renovation starts")
	_run(sim2, 120)
	check(sim2.structures.filter(func(s): return s.type == "hut" and s.style == 2).size() >= 2, "huts rebuilt in mud & thatch")
	var ctx: Dictionary = sim2.contracts.negotiation_ctx(sim2.unit_by_name("Alie"), "x", {}, false)
	check("bronze" in ctx["world"]["unknown_things_you_have_no_words_for"], "personas have no words for bronze yet")
	check(ctx["world"]["age"] == D.ERA_NAMES[2], "personas know which age they live in")

func test_research_contract() -> void:
	print("\n== Research contract (offline persona) ==")
	var sim = _new_sim()
	sim.scripted_ambush = false
	var u = sim.unit_by_name("Linghe")
	var ctx: Dictionary = sim.contracts.negotiation_ctx(u, "Find new wisdom", {"kind": "research"}, false, "", {}, [], "research")
	var r := Persona.propose(ctx)
	print("   [Linghe] ", r["speech"])
	var san: Dictionary = sim.contracts.sanitize(r["blueprint"], {"kind": "research"}, u)
	check(san["ok"] and san["blueprint"]["tech"] == "fire", "mystic Linghe seeks Friction Fire")
	var bad: Dictionary = sim.contracts.sanitize({"kind": "research", "tech": "bronze", "steps": [{"action": "build", "structure": "hut"}]}, {"kind": "research"}, u)
	check(bad["ok"] and bad["blueprint"]["tech"] != "bronze" and bad["blueprint"]["steps"].any(func(s): return s["action"] == "experiment"), "out-of-reach idea replaced, experiment step enforced")
	var c = sim.contracts.create(san["blueprint"], u, "Find new wisdom")
	check(sim.contracts.title(c.plan) == "Seeking Friction Fire", "the contract's title names the wisdom, not the plan id (%s)" % sim.contracts.title(c.plan))
	check(sim.contracts.title({"kind": "settle", "plan_id": "east_camp"}) == "east_camp" and sim.contracts.title({"kind": "settle", "plan_id": "x", "leader_id": "unit_"}) == "x", "a settle plan with no leader keeps its plan id, never another's name")
	I18N.setup("zh")
	check(sim.contracts.title(c.plan) == "探求" + I18N.t("Friction Fire"), "the contract's title is translated")
	I18N.setup("en")
	var t := 0.0
	while sim.contracts.is_running(c) and t < 400:
		_run(sim, 1.0)
		t += 1.0
	print("   finished at t=%ds status=%s, log: %s" % [t, c.status, c.events.slice(0, 3)])
	check(c.status == "done" and sim.has_tech("fire"), "research contract discovers Friction Fire")
	check(sim.evo.inventors.get("fire", "") == "Linghe", "the leader is credited as inventor")

## Every tr("...") / I.t("...") key used in the code must have a Chinese translation.
func test_translations() -> void:
	print("\n== Chinese translation coverage ==")
	var ZH = load("res://scripts/lang_zh.gd")
	var re := RegEx.create_from_string("(?:\\btr|I\\.t)\\(\\s*\"((?:[^\"\\\\\\n]|\\\\.)*)\"")
	var letters := RegEx.create_from_string("[A-Za-z]{2}")
	var markup := RegEx.create_from_string("\\[/?[a-z_]+(=[^\\]]*)?\\]|%[-+0-9.]*[dsf]")
	var missing: Array = []
	for f in DirAccess.get_files_at("res://scripts"): # (every script: a new one can't be missed)
		if not f.ends_with(".gd"): continue
		var src := FileAccess.get_file_as_string("res://scripts/" + f)
		for m in re.search_all(src):
			var k := m.get_string(1).c_unescape()
			if letters.search(markup.sub(k, "", true)) == null: continue
			if not ZH.STRINGS.has(k) and k not in missing: missing.append(k)
	# map data shown to the player: landmark templates, the random tribe's pools, scenarios
	var data_keys: Array = ["east", "west", "north", "south", "north-east", "north-west", "south-east", "south-west",
		"The tribe gathers around the bonfire, in a land no one has walked before."]
	for k in D.LANDMARK_KINDS: data_keys += D.LANDMARK_KINDS[k]["names"] + D.LANDMARK_KINDS[k]["texts"]
	for k in D.BASE_TEMPERAMENTS: data_keys += D.BASE_TEMPERAMENTS[k]["epithets"] + D.BASE_TEMPERAMENTS[k]["memories"]
	for f in D.BASE_FINDS.values(): # (a find's risk and what a load does in the stores: texts in data)
		for part in ["risk", "stored"]:
			for key in ["say", "memory", "learned"]:
				if f.get(part, {}).has(key): data_keys.append(f[part][key])
	var CS = preload("res://scripts/contract_system.gd") # (text tables kept as consts: tr() at their use, so the scan can't see them)
	for tbl in [CS.EFFECTS, CS.WAR_OBJECTIVE_TEXT, CS.SEEK_WORDS, CS.SEEK_ACTS]: data_keys += tbl.values()
	data_keys += D.BASE_TRIBE_NAMES + D.BASE_BIRTH_NAMES
	for h in D.BASE_CHOSEN: data_keys += [h["name"], h["epithet"], h["label"], h["desc"]]
	# culture packs carry their own Chinese (zh.json)
	for id in Cultures.ids():
		for k in Cultures.missing_zh(Cultures.by_id(id)): missing.append("[%s] %s" % [id, k])
	# the rule configs' texts: every config in the directory is checked, so a new one can't slip
	# through unchecked -- a config with no player-facing texts is exempted here, with its reason
	var cfg_exempt := {"audio": "its warn/danger keys hold synth cue ids (synth.gd recipes), not display texts"}
	for cf in DirAccess.get_files_at("res://config"):
		if not cf.ends_with(".json"): continue
		var cfg := cf.trim_suffix(".json")
		if cfg in cfg_exempt: continue
		for k in preload("res://scripts/config.gd").texts(preload("res://scripts/config.gd").load_cfg(cfg)):
			if not ZH.STRINGS.has(k) or ZH.STRINGS[k] == "": missing.append("[config/%s] %s" % [cfg, k])
			elif ZH.STRINGS[k].count("%") != k.count("%"): missing.append("[config/%s] placeholders: %s" % [cfg, k])
	for s in Scenarios.LIST:
		var sp: Dictionary = s.spec()
		data_keys += [s.INFO["name"], s.INFO["desc"], s.INFO["brief"]] + s.INFO["intro"]
		for lm in sp["landmarks"]: data_keys += [lm["name"], lm["text"]]
		for c in sp["tribe"]: data_keys += [c["name"], c["epithet"]] + c["memory"].map(func(m): return m["text"])
		for lb in sp["labels"]: data_keys.append(lb["text"])
		for tg in sp["script"]:
			for act in tg["do"]:
				if act.has("log"): data_keys.append(act["log"])
				if act.has("alert"): data_keys.append(act["alert"])
	for k in data_keys:
		if k != "" and not ZH.STRINGS.has(k) and k not in missing: missing.append(k)
	for k in missing: print("   missing: ", k)
	check(missing.is_empty(), "all %d-ish UI/game strings have Chinese text (%d missing)" % [ZH.STRINGS.size(), missing.size()])
	# GDScript % is positional: a translation must keep its placeholders' kinds in the same order
	var ph := RegEx.create_from_string("%[-+0-9.]*([dsf%])")
	var order := func(t: String) -> String: return "".join(ph.search_all(t).map(func(m): return m.get_string(1)))
	var swapped: Array = []
	for k in ZH.STRINGS:
		if order.call(k) != order.call(str(ZH.STRINGS[k])): swapped.append(k)
	for k in swapped: print("   placeholder order: ", k)
	check(swapped.is_empty(), "every translation keeps its placeholders in the same order (%d out of order)" % swapped.size())
	I18N.setup("zh")
	check(I18N.t("Wooden Palisade") == "木栅栏", "TranslationServer switches to Chinese")
	check(I18N.act("Building Hut") == "建造小屋", "activity strings translate for display")
	var sim = _new_sim()
	var u = sim.unit_by_name("Panshi")
	var ctx: Dictionary = sim.contracts.negotiation_ctx(u, "x", {}, false)
	var r := Persona.propose(ctx)
	print("   [盘石] ", r["speech"])
	check(r["speech"].contains("栅栏") and not r["speech"].contains("palisade"), "offline persona speaks Chinese")
	var ctx2: Dictionary = sim.contracts.negotiation_ctx(u, "x", {}, false, "不要墙，大一点", r["blueprint"])
	var r2 := Persona.propose(ctx2)
	print("   [盘石 回应] ", r2["speech"])
	check(r2["blueprint"]["capacity_target"] > r["blueprint"]["capacity_target"], "Chinese reply '大一点' is understood")
	I18N.setup("en")

func test_vice_slots() -> void:
	print("\n== Vice-Chieftain slots ==")
	var sim = _new_sim()
	var a = sim.unit_by_name("Alie")
	var p = sim.unit_by_name("Panshi")
	check(sim.appoint_block(a, "warchief") == "", "with one free slot, a War Chief can be appointed (no Tribal Code needed)")
	check(sim.appoint(a, "warchief"), "Alie becomes War Chief")
	check(sim.appoint_block(p, "steward") == "no_slot", "the single slot is now taken")
	check(sim.appoint_block(a, "steward") == "", "Alie can switch roles (her own slot is freed)")
	sim.stock["lore"] = 500
	for id in ["fire", "farming", "tools", "pottery", "domestication"]: sim.research(id)
	sim.research("code")
	check(sim.appoint(p, "steward"), "Tribal Code adds a second slot: Panshi becomes Steward")
	var b = sim.unit_by_name("Bai")
	check(sim.appoint(b, "steward") and b.title == "Steward" and p.title == "", "a new Steward takes over: the old one steps down (no two Stewards)")
	check(sim.dismiss("warchief") and a.title == "" and sim.vice["warchief"] == -1 and sim.appoint_block(p, "warchief") == "", "an office holder can be relieved, freeing the slot")
	sim.evo.traditions["council_of_elders"] = 1 # (with Tribal Code too)
	check(sim.vice_slots() <= 2, "never more slots than the two offices (%d)" % sim.vice_slots())
	# with little stone in store, the Steward sends some quarrying, whatever the policy
	var q = _new_sim()
	q.techs["tools"] = true
	q.stock["food"] = 200
	q.stock["stone"] = 0
	q.steward_policy = "wood"
	q.appoint(q.unit_by_name("Panshi"), "steward")
	q.time = D.DAY_LEN * 0.2
	for k in 6:
		for o in q.living():
			if o.role == "" and o.title == "": q.set_job(o, {})
		q.vice_timer = 0.0
		q.soc.round_start(0.1) # (a new round of placements, as soc.tick starts one every vice.every)
		q._update_vice(0.1)
	check(float(q.soc.weights(false).get("stone", 0.0)) > 0.0, "with no stone in store, stone is priced (even on the wood policy): %s" % str(q.soc.weights(false)))
	# buildings can't be placed on top of each other
	sim.stock["wood"] = 200
	check(sim.can_place("hut", D.VILLAGE) == "Too close to another building" and sim.can_place("hut", D.VILLAGE + Vector2(200, 150)) == "", "a new building may not overlap another")
	# the War Chief keeps a few on a beast at the village: the best fighters nearby, not everyone
	var w = _new_sim()
	w.time = D.DAY_LEN * 0.2
	w.appoint(w.unit_by_name("Alie"), "warchief")
	var far = w.unit_by_name("Bai")
	far.pos = D.VILLAGE + Vector2(-1800, 0)
	w.set_job(far, {})
	var beast = w.spawn_predator(D.VILLAGE + Vector2(250, 0), D.VILLAGE)
	beast.max_hp = 5000
	beast.hp = 5000
	for k in 4:
		w.vice_timer = 0.0
		w._update_vice(0.05)
	var att: Array = w.living().filter(func(u): return u.job.get("type", "") == "attack")
	check(att.size() == int(w.RULES["vice"]["fighters"]) and not far in att, "the War Chief keeps %d on the beast and calls no one from afar (%d)" % [int(w.RULES["vice"]["fighters"]), att.size()])
	# with everyday life on, people busy with an idle act still count as idle hands for the Steward
	var s2 = _new_sim()
	s2.life.on = true
	var st = s2.unit_by_name("Panshi")
	s2.appoint(st, "steward")
	var y = s2.unit_by_name("Yan")
	y.pos = D.VILLAGE + Vector2(40, 40)
	s2.set_job(y, {"type": "life", "act": "stroll", "t": 0.0, "time": 99.0, "phase": 0, "to": y.pos})
	s2.time = D.DAY_LEN * 0.2
	s2.vice_timer = 0.0
	s2._update_vice(0.1)
	check(y.job.get("type", "") != "life", "the Steward puts people at their idle pastimes to work (%s)" % y.job.get("type", ""))


func test_hardships() -> void:
	print("\n== Hardships: seasons, weather, wolves, sickness, famine ==")
	var sim = _new_sim()
	sim.hz.level = "normal"
	sim.scripted_ambush = false
	var alerts: Array = []
	sim.alert_raised.connect(func(a): alerts.append(a["text"]))
	check(sim.hz.season() == "Spring" and sim.hz.year() == 1, "the game starts in spring of Year 1")
	sim.tick(0.05)
	sim.time = D.DAY_LEN * 6 + 1.0 # first day of winter
	sim.tick(0.05)
	check(sim.hz.season() == "Winter", "Day 7 is winter")
	check(alerts.any(func(t): return "Winter has come" in t), "winter is announced")
	check(sim.hz.berry_mult() == 0.0 and sim.hz.food_mult("farm_plot") == 0.0, "no berries or harvest in winter")
	var u = sim.unit_by_name("Shan")
	u.pos = D.VILLAGE + Vector2(-700, 300) # far from any fire
	sim.night_amt = 1.0
	check(sim.hz.cold_rate(u, false) > 0.5 and sim.hz.cold_can_kill(), "a winter night away from the fire can kill")
	sim.techs["hide"] = true
	check(sim.hz.cold_rate(u, false) < 0.5, "fur cloaks (Hide Tailoring) cut the cold")
	check(sim.hz.cold_rate(u, true) == 0.0, "a fire keeps everyone warm")
	# blizzard -> natural disaster for contracts
	sim.hz.start_weather("blizzard")
	check(sim.hz.speed_mult() < 1.0 and sim.hz.sight_mult() < 1.0, "blizzards slow and blind")
	check(sim.flags.get("disaster_t", -1.0) == sim.time, "a blizzard counts as a natural disaster")
	# wolves
	var before: int = sim.predators.size()
	sim.hz.spawn_wolf_pack()
	var wolves: Array = sim.predators.filter(func(p): return p.kind == "wolf")
	check(wolves.size() >= 2 and sim.predators.size() > before, "a wolf pack of %d spawns" % wolves.size())
	check(alerts.any(func(t): return "Wolves howl" in t), "the pack is announced with an alert")
	# sickness spreads and heals
	var sim2 = _new_sim()
	sim2.hz.level = "normal"
	var a = sim2.unit_by_name("Alie")
	a.sick = 1.0
	var t := 0.0
	var spread := false
	var b2 = sim2.unit_by_name("Tuo")
	b2.pos = a.pos + Vector2(18, 0)
	for k in 200: # each 2 s check is a small chance; give it plenty of contact
		a.sick = 1.0
		sim2.hz.spread_t = 0.0
		sim2.hz._sickness(0.05)
		if b2.sick > 0:
			spread = true
			break
	b2.sick = 0.0
	while t < 120.0: # and the fever runs its course
		sim2.tick(0.05)
		if sim2.paused:
			sim2.pending_event = ""
			sim2.paused = false
		t += 0.05
	check(spread, "sickness spreads between people living close together")
	check(a.sick == 0.0 and a.immune_t > sim2.time, "the sick recover and are immune for a while")
	# famine warning
	var sim3 = _new_sim()
	sim3.hz.level = "normal"
	var msgs: Array = []
	sim3.alert_raised.connect(func(al): msgs.append(al["text"]))
	sim3.stock["food"] = 3
	sim3.hz._famine(11.0)
	check(msgs.any(func(m2): return "running low" in m2), "low food stores raise a warning")

func test_witness_memory() -> void:
	print("\n== One memory per death ==")
	var sim = _new_sim()
	var h = sim.predators.filter(func(p): return p.kind == "hunter" and p.clan == "ochre")[0]
	var v = sim.unit_by_name("Tuo")
	var w = sim.living().filter(func(o): return o != v)[0]
	w.pos = v.pos + Vector2(20, 0)
	sim.kill_unit(v, h)
	var about: Array = w.memory.filter(func(m): return tr(v.name) in str(m["text"]))
	check(about.size() == 1, "a clan's killing is remembered once by a witness (%d)" % about.size())
	sim.remember(w, "saw the same thing", 3)
	sim.remember(w, "saw the same thing", 3)
	check(w.memory.filter(func(m): return m["text"] == "saw the same thing").size() == 1, "the same memory is kept once")
	# A run of the same happening (a raid's deaths) doesn't wash out the rest of a life.
	var M: Dictionary = sim.RULES["memory"]
	for i in 8: sim.remember(w, "lived through day %d" % i, 5) # (a life: memories of their own)
	for o in sim.living().filter(func(o): return o != w):
		o.pos = w.pos + Vector2(20, 0)
		sim.kill_unit(o, h)
	var losses: Array = w.memory.filter(func(m): return m.get("kind", "") == "loss")
	check(losses.size() == int(M["per_kind"]), "of many deaths, the newest %d are remembered (%d)" % [int(M["per_kind"]), losses.size()])
	check(w.memory.filter(func(m): return str(m["text"]).begins_with("lived through")).size() == 8, "and the rest of their memories stay")
	check(w.memory.size() <= int(M["keep"]), "within the memory's size (%d)" % w.memory.size())
	for i in 40: sim.remember(w, "a great deed %d" % i, 9)
	check(w.memory.size() == int(M["keep"]), "at most `keep` memories (%d)" % w.memory.size())

func test_work_groups() -> void:
	print("\n== The tribe list groups people by their work ==")
	var sim = _new_sim()
	var u = sim.unit_by_name("Tuo")
	sim.set_job(u, {})
	check(sim.work_group(u) == "idle", "no work is idle")
	var n = sim.nodes_of("wood")[0]
	sim.set_job(u, {"type": "gather", "res": "wood", "node_id": n.id})
	check(sim.work_group(u) == "wood", "gathering wood is wood (%s)" % sim.work_group(u))
	sim.set_aside(u)
	sim.set_job(u, {"type": "meal"})
	check(sim.work_group(u) == "wood", "a meal doesn't count: the work set aside does (%s)" % sim.work_group(u))
	sim.set_job(u, {"type": "art", "leisure": true})
	u.resume_job = {}
	check(sim.work_group(u) == "idle", "a pastime is free time")
	sim.set_job(u, {"type": "build", "struct_id": -1})
	check(sim.work_group(u) == "build", "building is building")
	var ids: Array = sim.RULES["work_groups"]["groups"].map(func(g): return g["id"])
	for jt in sim.JOB_TYPES:
		if jt in sim.RULES["work_groups"]["set_aside"]: continue
		check(sim.RULES["work_groups"]["groups"].any(func(g): return jt in g["jobs"] or (jt == "gather")), "job type %s has a work group" % jt)
	check(ids.size() == len(ids.filter(func(i): return ids.count(i) == 1)), "work group ids are unique")

func test_rivals() -> void:
	print("\n== Rival clans ==")
	var sim = _new_sim()
	var ours_cap := 0
	for st in sim.structures:
		if st.owner == "village" and st.built: ours_cap += int(D.STRUCTURES[st.type].get("cap", 0))
	check(sim.structures.any(func(st): return st.owner == "rival:ochre") and sim.structures.any(func(st): return st.owner == "rival:heron"), "both rival villages stand on the map")
	check(sim.pop_cap() == ours_cap, "rival huts don't house our people (cap %d)" % sim.pop_cap())
	check(not sim.is_explored(D.RIVALS[0]["pos"]), "rival villages start hidden in the fog")
	var hunters: Array = sim.predators.filter(func(p): return p.kind == "hunter")
	check(hunters.size() == 2 * D.RIVALS.size(), "each clan sends out two peaceful hunters")
	# hunters leave villagers alone
	var u = sim.unit_by_name("Tuo")
	var h = hunters.filter(func(p): return p.clan == "heron")[0]
	sim.set_job(u, {})
	u.pos = h.pos + Vector2(12, 0)
	for i in 100: sim.tick(0.05)
	check(u.hp == u.max_hp, "a hunter beside a villager does not attack")
	check(sim.active_predators_near(h.pos, 200).filter(func(p): return p.kind == "hunter").is_empty(), "hunters don't count as threats")
	# Yinglong leaves peaceful clan hunters alone
	sim.guardian = E.Guardian.new()
	sim.guardian.pos = h.pos + Vector2(20, 0)
	var h_hp: float = h.hp
	for i in 40: sim._update_guardian(0.05)
	check(h.hp == h_hp and not h.dead, "the guardian dragon does not hunt peaceful clan hunters")
	sim.guardian = null
	check(sim.rivals.clans["heron"]["met"] and sim.pending_event == "contact_heron", "meeting their hunter is first contact too")
	var keep: Dictionary = sim.resolve_event("contact_heron", 2)
	check(keep["text"] != "" and sim.pending_event == "", "keeping our distance resolves the meeting")
	sim.paused = false
	# first contact
	var ochre: Dictionary = sim.rivals.clans["ochre"]
	sim.reveal(ochre["pos"], 200)
	sim.rivals.update(0.05)
	check(ochre["met"] and "contact_ochre" in sim.rivals.pending, "seeing their village makes first contact")
	sim.check_events()
	check(sim.pending_event == "contact_ochre" and sim.paused, "first contact pauses for a choice")
	var d: Dictionary = sim.event_def("contact_ochre")
	check(d["options"].size() == 3, "three ways to greet them")
	var rel0: float = ochre["relation"]
	var food0: float = sim.stock["food"]
	var r: Dictionary = sim.resolve_event("contact_ochre", 0)
	print("   ", r["text"])
	check(ochre["relation"] > rel0 + 15 and sim.stock["food"] == food0 - 20, "gifts cost food and win favour")
	check(sim.rivals.summary().size() == 2 and sim.contracts.env_data(D.SITES[0])["neighbors"].size() == 2 and sim.evo.world_ctx()["neighbors"].size() == 2, "met clans enter the personas' context")
	# killing a hunter angers the clan
	var rel1: float = ochre["relation"]
	var oh = sim.predators.filter(func(p): return p.clan == "ochre" and p.kind == "hunter")[0]
	sim.damage_pred(oh, 999, u, false)
	check(ochre["relation"] < rel1 - 25 and not ochre["grudges"].is_empty(), "killing their hunter brings a grudge")
	check(not sim.nodes.any(func(n): return n.kind == "carcass" and n.pos == oh.pos), "slain people leave no carcass")
	# raids
	sim.hz.level = "normal"
	ochre["relation"] = -60.0
	ochre["warriors"] = 4
	ochre["raid_t"] = 0.0
	ochre["last_demand"] = sim.time # (no messenger this time)
	ochre["soc"]["day"] = sim.day() # (its day is done: the levy stays at 4)
	var home_pos: Dictionary = {}
	for o in sim.living(): home_pos[o.id] = o.pos
	sim.stock["food"] = 0.0 # (nothing to take, and the tribe at home: war doesn't pay)
	sim.rivals.update(0.05)
	check(not sim.predators.any(func(p): return p.kind == "warrior" and p.clan == "ochre") and float(ochre["soc"]["raid"].get("net", 1.0)) <= 0.0, "a raid that doesn't pay is not made (%s)" % str(ochre["soc"]["raid"]))
	for o in sim.living(): o.pos = D.VILLAGE + Vector2(-900, 600) # (the tribe away, the stores full: it pays)
	sim.stock["food"] = 300.0
	ochre["raid_t"] = 0.0
	sim.rivals.update(0.05)
	for o in sim.living(): o.pos = home_pos[o.id]
	var band: Array = sim.predators.filter(func(p): return p.kind == "warrior" and p.clan == "ochre")
	check(band.size() >= 2 and band.all(func(p): return p.raid) and float(ochre["soc"]["raid"]["net"]) > 0.0, "a hostile clan sends a war band of %d when the raid pays (%.1f)" % [band.size(), float(ochre["soc"]["raid"].get("net", 0.0))])
	check(sim.active_predators_near(band[0].pos, 100).size() >= 1, "raiders are threats")
	for o in sim.living(): o.pos = D.VILLAGE + Vector2(-900, 600) # nobody home
	var w = band[0]
	w.pos = D.VILLAGE + Vector2(5, 5)
	w.goal = D.VILLAGE
	w.path = []
	w.band_id = -1 # (let loose: a band of a later age has struck, warfare.gd; test_war_band follows the band itself)
	sim.stock["food"] = 50.0
	for i in 20: sim.update_predator(w, 0.05)
	check(sim.stock["food"] < 50.0 and w.loot and w.fleeing, "raiders in an empty camp steal food and run")
	var steps := 0
	while not w.fled and steps < 4000:
		sim.update_predator(w, 0.05)
		steps += 1
	check(w.fled and w.pos.distance_to(ochre["pos"]) < 40, "the raider carries the loot home over the ford")
	# peaceful setting: no raids
	var sim2 = _new_sim()
	sim2.rivals.clans["ochre"]["relation"] = -80.0
	sim2.rivals.clans["ochre"]["raid_t"] = 0.0
	sim2.rivals.update(0.05)
	check(not sim2.predators.any(func(p): return p.kind == "warrior"), "with hardships off, neighbours never raid")

func test_diplomacy() -> void:
	print("\n== Diplomacy: envoys, parley, treaties ==")
	var sim = _new_sim()
	var R = sim.rivals
	for id in ["ochre", "heron"]: R.clans[id]["met"] = true
	var heron: Dictionary = R.clans["heron"]
	var u = sim.unit_by_name("Linghe")
	var arrived := []
	sim.envoy_arrived.connect(func(who, cid): arrived.append([who, cid]))
	check(R.send_envoy(u, "heron") == "" and u.role == "envoy", "an envoy sets out")
	check(R.envoy_block(sim.unit_by_name("Bai"), "heron") != "", "one envoy per clan at a time")
	check(not sim.contracts.available_helpers().has(u), "envoys can't be drafted into contracts")
	var t := 0.0
	while arrived.is_empty() and t < 240.0:
		sim.tick(0.05)
		if sim.paused and arrived.is_empty():
			sim.pending_event = ""
			sim.paused = false
		t += 0.05
	check(not arrived.is_empty() and arrived[0][1] == "heron" and sim.paused, "the envoy reaches their village and the parley begins (%.0fs)" % t)
	check(u.pos.distance_to(heron["pos"]) < 160, "the envoy stands at their village")
	# an offer of bare peace is not enough: the chief counters
	var offer: Dictionary = R.empty_terms()
	offer["treaty"] = "peace"
	var ctx: Dictionary = R.parley_ctx(u, "heron", offer, "Let our peoples live in peace.", [], 0)
	check(ctx["chief"]["name"] != "" and ctx["inclination"] != "", "the chief's node gets mood, grudges and the offer")
	var rep: Dictionary = R.chief_reply(ctx, u)
	print("   [Ama] ", rep["speech"])
	check(rep["verdict"] == "counter" and rep["terms"]["tribe_gives"]["food"] > 0, "the offline chief counters, asking for food")
	check(R.deal_value("heron", rep["terms"], u, 0) >= 0, "the counter-offer is one the clan would accept")
	# untrusted LLM terms
	var junk: Dictionary = R.sanitize_terms({"treaty": "Eternal Alliance", "days": 999, "tribute": "50", "tribe_gives": {"food": 9999, "gold": 5}, "clan_gives": {"wood": -4}}, offer)
	check(junk["treaty"] == "none" and junk["days"] == 40 and junk["tribe_gives"]["food"] <= int(sim.stock["food"]) and junk["clan_gives"]["wood"] == 0 and not junk["tribe_gives"].has("gold"), "LLM terms are whitelisted and clamped")
	var greedy: Dictionary = R.empty_terms()
	greedy["treaty"] = "peace"
	greedy["clan_gives"]["food"] = 60
	var held: Dictionary = R.check_reply("heron", {"verdict": "accept", "speech": "Yes, all of it!", "terms": greedy}, greedy, u, 0, R.chief_reply(R.parley_ctx(u, "heron", greedy, "", [], 0), u))
	check(held["verdict"] != "accept", "an LLM chief can't give the clan away (%s)" % held["verdict"])
	# seal the counter-offer
	var food0: float = sim.stock["food"]
	var rel0: float = heron["relation"]
	var what: String = R.seal(u, "heron", rep["terms"], 1)
	print("   sealed: ", what)
	check(R.has_treaty("heron", "peace") and heron["relation"] > rel0, "peace is sealed and the Heron warm to us")
	check(sim.stock["food"] < food0, "the agreed food changes hands")
	check(u.memory.any(func(m): return "sealed an agreement" in m["text"]), "the envoy remembers the treaty")
	R.end_parley(u, "heron")
	check(u.role == "" and u.job.get("type", "") == "move", "after the parley the envoy walks home")
	# peace stops raids
	sim.hz.level = "normal"
	heron["relation"] = -60.0
	heron["raid_t"] = 0.0
	heron["warriors"] = 4
	R.update(0.05)
	check(not sim.predators.any(func(p): return p.clan == "heron" and p.kind == "warrior"), "no raids while the peace holds")
	# breaking the peace
	var hh = sim.predators.filter(func(p): return p.clan == "heron" and p.kind == "hunter")[0]
	heron["relation"] = 0.0
	var rel1: float = heron["relation"]
	sim.damage_pred(hh, 999, sim.unit_by_name("Alie"), false)
	check(not R.has_treaty("heron", "peace") and heron["relation"] <= rel1 - 55 and heron["grudges"].any(func(g): return "broke the peace" in g), "killing their people breaks the peace")
	# tribute
	var ochre: Dictionary = R.clans["ochre"]
	var trib: Dictionary = R.empty_terms()
	trib["treaty"] = "peace"
	trib["tribute"] = 3
	R.seal(sim.unit_by_name("Alie"), "ochre", trib, 0)
	sim.stock["food"] = 40.0
	sim.time += D.DAY_LEN
	R.update(0.05)
	check(absf(sim.stock["food"] - 37.0) < 0.01, "tribute is paid each day (%.1f food left)" % sim.stock["food"])
	sim.stock["food"] = 1.0
	sim.time += D.DAY_LEN
	R.update(0.05)
	check(not R.has_treaty("ochre", "peace"), "an unpaid tribute ends the peace")
	# demands
	ochre["demand"] = 20
	sim.stock["food"] = 50.0
	var d: Dictionary = sim.event_def("demand_ochre")
	check(d["options"].size() == 2 and "20" in d["text"], "a messenger demands food")
	sim.resolve_event("demand_ochre", 0)
	check(sim.stock["food"] == 30.0 and ochre["raid_t"] > D.DAY_LEN, "paying buys time")
	ochre["warriors"] = 4
	ochre["relation"] = -40.0
	sim.resolve_event("demand_ochre", 1)
	check(sim.predators.any(func(p): return p.clan == "ochre" and p.kind == "warrior" and p.raid), "refusing brings the war band")
	# peace expires
	var hr: Dictionary = R.empty_terms()
	hr["treaty"] = "hunting_rights"
	hr["days"] = 5
	R.seal(u, "ochre", hr, 0)
	check(R.has_treaty("ochre", "hunting_rights") and R.treaty_text("ochre") != "", "hunting rights are granted")
	sim.time += D.DAY_LEN * 6
	R.update(0.05)
	check(not R.has_treaty("ochre", "hunting_rights"), "treaties expire")

func test_war_and_trade() -> void:
	print("\n== War contracts, trade caravans, knowledge ==")
	var sim = _new_sim()
	var R = sim.rivals
	for id in ["ochre", "heron"]: R.clans[id]["met"] = true
	R.pending.clear()
	var u = sim.unit_by_name("Alie")
	var terms := {"kind": "war", "target": "heron", "objective": "loot", "crew_size": 5}
	var ctx: Dictionary = sim.contracts.negotiation_ctx(u, "Raid the Heron Clan", terms, true, "", {}, [], "war")
	check(ctx["env"]["enemies_known"].size() == 2 and ctx["max_crew"] >= 5, "the war leader knows the enemies and our fighters")
	var r := Persona.propose(ctx)
	print("   [Alie] ", r["speech"])
	var san: Dictionary = sim.contracts.sanitize(r["blueprint"], terms, u)
	var acts: Array = san["blueprint"]["steps"].map(func(st): return st["action"])
	check(san["ok"] and san["blueprint"]["target"] == "heron" and san["blueprint"]["objective"] == "loot", "the war plan honours the Chieftain's terms")
	check(acts.slice(-3) == ["assault", "loot", "return"] and "heavy_losses" in san["blueprint"]["abort_conditions"], "war plans follow the fixed skeleton (%s)" % ", ".join(acts))
	var junk: Dictionary = sim.contracts.sanitize({"kind": "war", "target": "Atlantis", "objective": "nuke", "crew_size": 99, "steps": [{"action": "build", "structure": "hut"}, {"action": "scout", "duration_sec": 999}]}, {"kind": "war"}, u)
	check(junk["ok"] and junk["blueprint"]["target"] in R.clans and junk["blueprint"]["objective"] == "loot" and junk["blueprint"]["crew_size"] <= 6 and junk["blueprint"]["steps"][0]["duration_sec"] == 25, "LLM war plans are whitelisted and clamped")
	# fight it out
	var c = sim.contracts.create(san["blueprint"], u, "Raid the Heron Clan")
	check(c.kind == "war" and c.crew_ids.size() == 5, "a war party of %d sets out" % c.crew_ids.size())
	var food0: float = sim.stock["food"]
	var rel0: float = R.clans["heron"]["relation"]
	var t := 0.0
	var saw_guards := false
	while sim.contracts.is_running(c) and t < 500.0:
		sim.tick(0.05)
		t += 0.05
		if sim.predators.any(func(p): return p.guard and not p.dead): saw_guards = true
		if c.status == "interrupted": sim.contracts.resolve(c, "press_on")
		if sim.paused:
			if sim.pending_event != "": sim.resolve_event(sim.pending_event, 0 if sim.pending_event.begins_with("demand_") else (1 if sim.pending_event.begins_with("submit_") else 2)) # (sparing a beaten clan would undo the feud)
			sim.paused = false
	print("   status %s after %.0fs: %s" % [c.status, t, c.flags.get("spoils", "-")])
	check(saw_guards, "their warriors turn out to defend the village")
	check(c.status == "done" and c.flags.get("spoils", "") != "", "the war party wins and comes home")
	check(sim.stock["food"] > food0 - 20 and R.clans["heron"]["relation"] < rel0 - 30, "loot taken; the Heron now hate us (%d)" % R.clans["heron"]["relation"])
	check(sim.living().filter(func(o): return o.memory.any(func(m): return "war party" in m["text"])).size() >= 1, "the warriors remember the war")
	# burning and breaking
	var huts0: int = sim.structures.filter(func(st): return st.owner == "rival:ochre" and st.type in ["hut", "large_hut"]).size()
	R.war_spoils("ochre", "burn", c)
	check(sim.structures.filter(func(st): return st.owner == "rival:ochre" and st.type in ["hut", "large_hut"]).size() == huts0 - 2, "burning destroys their huts")
	R.war_spoils("ochre", "break", c)
	check(R.clans["ochre"]["warriors"] == 0 and R.clans["ochre"]["raid_t"] >= D.DAY_LEN * 6, "breaking their warriors stops raids for days")
	# heavy losses wake the leader
	var sim2 = _new_sim()
	for id in sim2.rivals.clans: sim2.rivals.clans[id]["met"] = true
	var u2 = sim2.unit_by_name("Panshi")
	var bp2: Dictionary = sim2.contracts.sanitize({"kind": "war", "target": "ochre", "objective": "break", "crew_size": 4}, {"kind": "war"}, u2)["blueprint"]
	var c2 = sim2.contracts.create(bp2, u2, "war")
	c2.status = "executing"
	for id in c2.crew_ids.slice(1, 3): sim2.kill_unit(sim2.unit_by_id(id), null)
	sim2.contracts.update(0.05)
	check(c2.status == "interrupted" and c2.abort_reason == "heavy_losses" and "retreat" in sim2.contracts.allowed_effects(c2), "heavy losses wake the war leader's LLM node")
	var em := Persona.emergency(sim2.contracts.emergency_ctx(c2))
	check(em["options"].size() >= 2, "the leader offers choices after heavy losses")
	# trade caravans
	var sim3 = _new_sim()
	var heron: Dictionary = sim3.rivals.clans["heron"]
	heron["met"] = true
	heron["relation"] = 40.0
	heron["trade_t"] = 0.0
	heron["soc"]["day"] = sim3.day() # (its day done: what it is short of stays as set)
	heron["soc"]["short"] = {}
	sim3.rivals.update(0.05)
	check(not sim3.predators.any(func(p): return p.kind == "trader"), "a clan whose prices are ours has nothing to trade for (gain %.2f)" % float(heron["soc"]["trade"]["gain"]))
	heron["soc"]["short"] = {str(sim3.rivals.C["traders"]["serves"][str(heron["wants"])]): 0.8} # (short of what it wants: it pays well for it)
	heron["trade_t"] = 0.0
	sim3.rivals.update(0.05)
	var tr_ = sim3.predators.filter(func(p): return p.kind == "trader")
	check(tr_.size() == 1 and tr_[0].clan == "heron", "a friendly clan short of what we have sends a trader (gain %.2f)" % float(heron["soc"]["trade"]["gain"]))
	check(sim3.active_predators_near(tr_[0].pos, 100).is_empty(), "traders are not threats")
	tr_[0].pos = tr_[0].goal + Vector2(5, 0)
	tr_[0].path = []
	sim3.update_predator(tr_[0], 0.05)
	check(tr_[0].arrived and "trade_heron" in sim3.rivals.pending, "the trader reaches our fire and offers goods")
	var d: Dictionary = sim3.event_def("trade_heron")
	check(d["options"].size() == 4, "two trades, a lesson in their craft, or no deal")
	var wood0: float = sim3.stock["wood"]
	var food1: float = sim3.stock["food"]
	sim3.resolve_event("trade_heron", 0)
	check(sim3.stock["wood"] == wood0 - 15 and sim3.stock["food"] > food1 and tr_[0].fleeing, "goods change hands and the trader heads home")
	# knowledge from the parley table
	sim3.techs["fire"] = true
	var tl: Array = sim3.rivals.teachable("heron")
	check("pottery" in tl and not "totems" in tl, "they can teach what we're ready to learn (%s)" % ", ".join(tl))
	var ins0: float = sim3.evo.insight_frac("pottery")
	var lesson: Dictionary = sim3.rivals.empty_terms()
	lesson["teach"] = "pottery"
	check(sim3.rivals.deal_value("heron", lesson, sim3.unit_by_name("Linghe")) < sim3.rivals.deal_value("heron", sim3.rivals.empty_terms(), sim3.unit_by_name("Linghe")), "secrets cost more at the parley")
	var bad: Dictionary = sim3.rivals.sanitize_terms({"teach": "bronze"}, sim3.rivals.empty_terms(), "heron")
	check(bad["teach"] == "", "a clan can't teach what it doesn't know")
	sim3.rivals.seal(sim3.unit_by_name("Linghe"), "heron", lesson, 0)
	check(sim3.evo.insight_frac("pottery") > ins0 + 0.5, "being taught a secret brings it within reach (%d%%)" % roundi(sim3.evo.insight_frac("pottery") * 100))

func test_night_rest() -> void:
	print("\n== Night rest ==")
	var sim = _new_sim()
	for p in sim.predators: p.fled = true # no clan folk or beasts about
	var u = sim.unit_by_name("Tuo")
	sim.assign_gather(u, "wood")
	var job: Dictionary = u.job
	sim.time = D.DAY_LEN * 0.745 # nights are short: keep this test inside one
	for i in 120: sim.tick(0.05)
	check(u.sleeping and u.job == job, "at night a worker goes to bed and keeps the day's job waiting (%s)" % u.act)
	var abed: Array = sim.living().filter(func(o): return o.sleeping)
	check(abed.size() == sim.living().filter(func(o): return o.role in ["", "child"]).size(), "everyone without a mission sleeps, children too (%d)" % abed.size())
	var in_huts: Array = abed.filter(func(o): return sim.in_hut(o))
	check(in_huts.all(func(o): return sim.near_warmth(o)), "a hut keeps its sleepers warm")
	var caps := {}
	for o in in_huts: caps[o.bed_id] = caps.get(o.bed_id, 0) + 1
	check(caps.keys().all(func(id): return caps[id] <= int(D.STRUCTURES[sim.struct_by_id(id).type]["cap"])), "huts hold no more sleepers than they house")
	check(not in_huts.is_empty(), "the huts are used (%d inside, %d by the fire)" % [in_huts.size(), abed.size() - in_huts.size()])
	check(sim.night_ff(), "with the whole tribe asleep and nothing stirring, the night can fast-forward")
	# the Steward hands out no work at night
	sim.appoint(sim.unit_by_name("Panshi"), "steward")
	sim.vice_timer = 0
	sim.tick(0.05)
	check(sim.living().all(func(o): return o.sleeping or o.act == "Going to sleep"), "the Steward doesn't put sleepers to work")
	# a night order keeps someone up
	var w = sim.unit_by_name("Alie")
	sim.assign_gather(w, "wood")
	for i in 40: sim.tick(0.05)
	check(not w.sleeping and w.act != "Going to sleep", "an order given at night is carried out (%s)" % w.act)
	# danger wakes the camp
	var wolf = sim.spawn_predator(D.VILLAGE + Vector2(300, 0))
	wolf.kind = "wolf"
	wolf.raid_t = 60.0
	sim.tick(0.05)
	sim.tick(0.05)
	check(sim.night_alarm, "a beast at the village rouses the camp")
	check(u.sleeping and u.act == "Sheltering in a hut" and u.job.get("type", "") == "gather", "people in huts shelter inside instead of going back to work (%s)" % u.act)
	wolf.dead = true
	for i in 180: sim.tick(0.05)
	check(not sim.night_alarm and u.act == "Sleeping in a hut", "with the danger gone they sleep on (%s)" % u.act)
	# a pack in the woods doesn't wake the village; an outdoor sleeper near it keeps watch
	var far = sim.spawn_predator(D.VILLAGE + Vector2(-900, 0))
	far.kind = "wolf"
	far.raid_t = 60.0
	sim.tick(0.05)
	check(not sim.night_alarm, "a wolf far out in the woods does not rouse the camp")
	var camper = sim.unit_by_name("Yan")
	sim.wake(camper)
	sim.set_job(camper, {})
	camper.pos = far.pos + Vector2(120, 0)
	camper.bed_id = -1
	camper.bed_pos = camper.pos
	camper.sleeping = true
	sim.lod_on = false # (one tick: everyone updates in it, whatever their id)
	sim.tick(0.05)
	check(not camper.sleeping and camper.act == "Keeping watch", "someone sleeping in the open wakes and keeps watch when a beast is near (%s)" % camper.act)
	far.dead = true
	# dawn
	sim.time = D.DAY_LEN * 0.97
	sim.tick(0.05)
	check(not u.sleeping and u.job.get("type", "") == "gather", "at dawn the worker gets back to work")

func test_night_contracts() -> void:
	print("\n== Contracts at night ==")
	var sim = _new_sim()
	sim.scripted_ambush = false
	for p in sim.predators: p.fled = true
	var u = sim.unit_by_name("Linghe")
	var ctx: Dictionary = sim.contracts.negotiation_ctx(u, "Find new wisdom", {"kind": "research"}, false, "", {}, [], "research")
	var san: Dictionary = sim.contracts.sanitize(Persona.propose(ctx)["blueprint"], {"kind": "research"}, u)
	var c = sim.contracts.create(san["blueprint"], u, "Find new wisdom")
	for i in 200: sim.tick(0.05)
	sim.time = D.DAY_LEN * 0.745
	for i in 200: sim.tick(0.05)
	check(u.sleeping, "wisdom seekers sleep at night too (%s)" % u.act)
	var st: float = c.state_t
	var pr: float = c.progress
	for i in 40: sim.tick(0.05)
	check(c.state_t == st and c.progress == pr and c.substate == "Camping for the night", "a peaceful contract's clock stops while its camp sleeps")
	sim.time = D.DAY_LEN * 0.97
	for i in 40: sim.tick(0.05)
	check(not u.sleeping and c.state_t > st, "at dawn the experiment goes on")

func test_herd() -> void:
	print("\n== Pack oxen ==")
	var sim = _new_sim()
	for p in sim.predators: p.fled = true
	sim.research("domestication")
	check(sim.oxen == 0 and sim.carry_cap(sim.unit_by_name("Tuo")) == 10, "knowing domestication alone gives no oxen")
	var pen = sim.add_structure("aurochs_pen", D.VILLAGE + Vector2(-200, 150))
	sim.complete_structure(pen, null)
	check(sim.oxen == 1 and sim.ox_cap() == 2, "a new pen comes with its first calf (room for 2)")
	var g: Array = ["Tuo", "Shan", "Bai"].map(func(nm): return sim.unit_by_name(nm))
	for u in g: sim.assign_gather(u, "wood")
	for i in 60: sim.tick(0.05)
	var led: Array = sim.living().filter(func(u): return u.ox)
	check(led.size() == 1 and led[0].job.get("type", "") == "gather" and sim.carry_cap(led[0]) == 15, "one ox, one gatherer with a bigger load")
	check(sim.living().filter(func(u): return sim.carry_cap(u) == 10).size() == sim.living().size() - 1, "everyone else carries the usual load")
	# oxen eat; with nothing to eat, one is slaughtered
	sim.stock["food"] = 0.0
	sim.oxen = 2
	pen.built = true
	for i in 95: sim._herd(1.0)
	check(sim.oxen == 1 and sim.stock["food"] >= 19.0, "a starving herd loses an ox to the pot (+20 food)")
	sim.stock["food"] = 100.0
	var f0: float = sim.stock["food"]
	sim.ox_care = 0.0
	for i in 10: sim._herd(1.0)
	check(sim.stock["food"] < f0, "oxen eat from the stores, and neglected ones give no milk")
	check(not sim.oxen_working(), "neglected oxen won't carry")
	sim._lend_oxen()
	check(g.all(func(u): return not u.ox), "so no gatherer gets one")
	# someone goes to tend them
	sim.ox_care = 40.0
	sim.herd_t = 0.0
	sim.time = D.DAY_LEN * 2 + 10.0
	sim.tick(0.05)
	var herder: Array = sim.living().filter(func(u): return u.job.get("type", "") == "tend")
	check(herder.size() == 1, "a villager is sent to tend the oxen")
	for i in 600:
		sim.tick(0.05)
		if sim.ox_care >= 99.0: break
	check(sim.ox_care >= 99.0 and herder[0].job.get("type", "") != "tend", "tending restores their care, then back to work (%s)" % herder[0].act)
	# a calf at dawn when there is room, food and care
	sim.stock["food"] = 100.0
	sim.time = D.DAY_LEN * 3 + 2.0
	sim._herd(0.05)
	check(sim.oxen == 2, "a calf is tamed at dawn while the pen has room")
	sim.time = D.DAY_LEN * 4 + 2.0
	sim._herd(0.05)
	check(sim.oxen == 2, "but never beyond 2 per pen")

func test_finds() -> void:
	print("\n== Natural finds ==")
	var sim = _new_sim()
	for p in sim.predators: p.fled = true
	sim.DISC = sim.DISC.duplicate(true) # (this test checks who can recognise what, not luck: make noticing certain)
	for g in sim.DISC["groups"]: sim.DISC["groups"][g]["chance"] = 50.0
	var missing: Array = D.FINDS.keys().filter(func(id): return D.FINDS[id]["count"] > 0 and not sim.nodes.any(func(n): return n.kind == id))
	check(missing.is_empty(), "every kind of find is somewhere on the map (missing: %s)" % ", ".join(missing))
	check(sim.known_finds.is_empty(), "nothing is known at the start")
	var mush = sim.nodes.filter(func(n): return n.kind == "mushroom")[0]
	var picked = sim.find_node("food", mush.pos, -1, 60.0)
	check(picked == null or picked.kind != "mushroom", "unknown finds can't be gathered")
	var u = sim.unit_by_name("Tuo")
	sim.set_job(u, {})
	u.pos = mush.pos + Vector2(30, 0)
	sim.reveal(mush.pos, 200)
	for i in 20: sim.tick(0.05)
	check(sim.knows_find("mushroom"), "walking up to one discovers it")
	var line: Dictionary = sim.log_lines.filter(func(e): return "Forest Mushrooms" in e["text"])[0]
	check(line["who"][0]["id"] == u.id, "the finder gets the credit in the chronicle")
	check(sim.find_node("food", mush.pos, -1, 60.0) != null, "and the tribe can gather it now")
	# healing plants need someone with lore to recognise them
	var willow = sim.nodes.filter(func(n): return n.kind == "willow")[0]
	sim.reveal(willow.pos, 200)
	var plain: Array = sim.living().filter(func(o): return o.lv("lore") == 0)
	var wise: Array = sim.living().filter(func(o): return o.lv("lore") >= 1)
	for o in sim.living():
		sim.set_job(o, {})
		o.pos = D.VILLAGE
	plain[0].pos = willow.pos + Vector2(20, 0)
	for i in 20: sim.tick(0.05)
	check(not sim.knows_find("willow"), "someone without lore walks past willow bark")
	wise[0].pos = willow.pos + Vector2(20, 0)
	for i in 20: sim.tick(0.05)
	check(sim.knows_find("willow"), "a person with lore recognises it")
	# willow-bark tea
	var sick = sim.unit_by_name("Shan")
	sick.sick = 1.0
	sim.stock["herbs"] = 3.0
	sim.unit_needs(sick, 0.05)
	check(sim.stock["herbs"] == 2.0 and sim.time < sick.herb_t, "a fevered person drinks willow-bark tea from the herbs")
	var r_tea: float = sim.hz.heal_rate(sick, false)
	sick.herb_t = -1.0
	check(r_tea > sim.hz.heal_rate(sick, false) * 2.0, "and recovers faster")
	# bronze needs copper and tin
	for id in ["fire", "tools", "domestication"]: sim.techs[id] = true
	check(not sim.evo.prereqs_met("bronze"), "Bronze can't be reached before copper and tin are found")
	sim.known_finds["copper"] = 1
	sim.known_finds["tin"] = 1
	check(sim.evo.prereqs_met("bronze"), "with both ores found it can")
	sim.techs["bronze"] = true
	sim.add_structure("smelter", D.VILLAGE + Vector2(150, 150), true)
	sim.stock["copper"] = 0.0
	sim.stock["tin"] = 0.0
	check(not sim.has_bronze(), "a smelter without ore arms no one")
	sim.stock["copper"] = 3.0
	sim.stock["tin"] = 2.0
	check(sim.has_bronze(), "with copper and tin it does")
	# honey lifts the spirit; fish are iced over in winter
	sim.devotion = 0.0
	u.carry_kind = "honey"
	sim._find_effects(u, 10)
	check(sim.devotion > 0.0, "a load of honey raises devotion")
	sim.known_finds["fish"] = 1
	var fish = sim.nodes.filter(func(n): return n.kind == "fish")[0]
	check(sim._can_gather_find(fish), "fish can be caught in the warm seasons")
	sim.hz.level = "normal"
	sim.time = D.DAY_LEN * sim.hz.SEASON_DAYS * 3 + 10.0
	check(sim.hz.winter() and not sim._can_gather_find(fish), "but not through winter ice")

func test_nature() -> void:
	print("\n== Forces of nature ==")
	var sim = _new_sim()
	for p in sim.predators: p.fled = true
	var nat = sim.nat
	# wildfire
	# (far from home: nobody comes to fight it, so it burns out by itself)
	var tree = sim.nodes.filter(func(n): return n.kind == "tree" and n.pos.distance_to(D.VILLAGE) > 1000 and sim.nodes.filter(func(o): return o.kind == "tree" and o.pos.distance_to(n.pos) < 60).size() >= 3)[0]
	nat.ignite(tree)
	check(nat.burning.has(tree.id) and "Wildfire" in nat.status() or nat.status().has(sim.tr("Wildfire")), "a tree catches fire: wildfire")
	var u = sim.unit_by_name("Tuo")
	sim.set_job(u, {})
	u.pos = tree.pos + Vector2(20, 0)
	var hp0: float = u.hp
	for i in 30: sim.tick(0.05)
	check(u.hp < hp0, "people too close to the flames get burned")
	for i in 4000:
		sim.tick(0.05)
		if nat.burning.is_empty(): break
	check(nat.burning.is_empty() and tree.kind == "burnt" and nat.fire_size >= 1, "the fire burns out and leaves burnt trees (%d)" % nat.fire_size)
	# lightning on a person
	var v = sim.unit_by_name("Shan")
	v.hp = v.max_hp
	nat._hit_person(v)
	check(not v.dead and v.memory.any(func(m): return "lightning" in m["text"]), "someone struck by lightning can live, touched by the sky")
	var w = sim.unit_by_name("Bai")
	w.hp = 5.0
	nat._hit_person(w)
	check(w.dead and sim.log_lines.any(func(e): return "struck by lightning" in e["text"]), "or die of it, and the chronicle says how")
	# fire from the sky before Friction Fire
	check(not sim.has_tech("fire"), "(no fire yet)")
	var before: float = sim.evo.insight["fire"]
	nat._sky_fire(sim.unit_by_name("Linghe").pos + Vector2(50, 0))
	check(nat.sky_fire_given and sim.evo.insight["fire"] > before, "lightning near people gives the tribe its first fire")
	# spring flood
	sim.hz.level = "normal"
	var dock = sim.add_structure("fishing_dock", _by_river(0, 60), true)
	var r = sim.unit_by_name("Yan")
	sim.set_job(r, {})
	r.pos = _by_river(120, 150)
	nat.flood_day = sim.day()
	nat.flood_at = sim.time + 14.0
	nat.flood_warned = false
	sim.tick(0.05)
	sim.tick(0.05)
	check(nat.flood_warned and r.job.get("flee", false), "when the river rises, people near the banks run for high ground")
	check(nat.alarm(), "a rising river wakes the camp")
	for i in 300: sim.tick(0.05)
	check(nat.flooding() and not dock.built, "the flood damages riverside buildings")
	for i in 1000:
		sim.tick(0.05)
		if not nat.flooding(): break
	var farm = sim.add_structure("farm_plot", _by_river(200, 250), true)
	check(nat.food_mult(farm) > 1.3, "the silt makes riverside fields richer afterwards")
	# the Fire Mountain
	var near = sim.unit_by_name("Qiao")
	near.pos = D.VOLCANO + Vector2(-200, 200)
	near.hp = near.max_hp
	nat.erupt()
	check(near.hp < near.max_hp, "the eruption burns anyone near the mountain")
	check(sim.nodes.any(func(n): return n.kind == "obsidian"), "and leaves obsidian on its slopes")
	for i in 400: sim.tick(0.05)
	check(nat.ash > 0.5 and nat.grow_mult() < 0.8 and nat.sight_mult() < 0.9, "ash darkens the sky, slows growth and shortens sight")
	# eclipse
	var sim2 = _new_sim()
	sim2.hz.level = "normal"
	sim2.time = D.DAY_LEN * 2 + D.DAY_LEN * 0.35
	sim2.nat.eclipse_at = sim2.time
	sim2.nat.quake_at = INF
	sim2.nat.erupt_at = INF
	for i in 140:
		sim2.tick(0.05)
		if sim2.pending_event != "": break
	check(sim2.pending_event == "eclipse" and sim2.nat.darkness() > 0.9, "the sun is devoured at midday, and the chieftain must answer")
	for o in sim2.living(): o.skills["lore"]["lv"] = 0
	var res: Dictionary = sim2.resolve_event("eclipse", 2)
	sim2.paused = false
	check(sim2.nat.panicking(), "a shaman with no answer: the people panic")
	for i in 120: sim2.tick(0.05)
	check(sim2.living().any(func(o): return o.act == "Hiding in a hut"), "and hide in their huts")
	sim2.techs["totems"] = true
	sim2.nat.panic_until = -1.0
	var lore0: float = sim2.stock["lore"]
	sim2.nat.resolve("eclipse", 2)
	check(sim2.stock["lore"] >= lore0 + 20 and not sim2.nat.panicking(), "with the totems' knowledge the omen calms the tribe and teaches it")
	# earthquake
	var built: int = sim2.structures.filter(func(st): return st.built and sim2.ours(st)).size()
	sim2.nat.quake()
	check(sim2.structures.filter(func(st): return st.built and sim2.ours(st)).size() < built, "an earthquake brings buildings down")

func test_settling() -> void:
	print("\n== Distance and settlements ==")
	var sim = _new_sim()
	for p in sim.predators: p.fled = true
	# walking far costs food; loads slow the walk
	var a = sim.unit_by_name("Tuo")
	var b = sim.unit_by_name("Shan")
	for u in [a, b]:
		sim.set_job(u, {})
		u.hunger = 80.0
	a.pos = D.VILLAGE
	sim.go_to(a, D.VILLAGE + Vector2(-600, 0))
	for i in 100:
		sim.step_move(a, 0.05, 58.0)
		sim.unit_needs(a, 0.05)
		sim.unit_needs(b, 0.05)
	check(a.hunger < b.hunger - 0.8, "walking far makes people hungrier (%.1f vs %.1f)" % [a.hunger, b.hunger])
	var v0: float = sim.unit_speed(a)
	a.carry_amt = 8
	check(sim.unit_speed(a) < v0 * 0.9, "a load slows the walk home")
	a.carry_amt = 0
	# a Granary takes food in closer to the fields
	var gran = sim.add_structure("granary", D.VILLAGE + Vector2(-500, 0), true)
	a.pos = gran.pos + Vector2(-100, 0)
	var dp: Vector2 = sim._dropoff_point({"dropoff": -1, "res": "food"}, a)
	check(dp == gran.pos, "food is dropped at the nearest Granary")
	check(sim._dropoff_point({"dropoff": -1, "res": "wood"}, a) == D.VILLAGE, "wood still goes to the village")
	# food storage: the village keeps 80, each Granary 100 more; the rest rots fast
	gran.built = false
	check(sim.food_cap() == 80, "the village alone stores 80 food")
	gran.built = true
	check(sim.food_cap() == 180, "a Granary stores 100 more")
	gran.built = false
	sim.stock["food"] = 200.0
	sim.tick(1.0)
	var lost_over: float = 200.0 - sim.stock["food"]
	sim.stock["food"] = 80.0
	sim.tick(1.0)
	var lost_in: float = 80.0 - sim.stock["food"]
	check(lost_over > lost_in * 5.0, "food over the limit rots fast (%.1f vs %.2f a second)" % [lost_over, lost_in])
	check(sim.alerts.any(func(a): return "Granary" in a["text"]), "and the tribe is told to build a Granary")
	# a crowded village sends people to a settlement with empty beds
	var c = E.Contract.new()
	c.id = sim.uid()
	c.kind = "settle"
	c.status = "done"
	c.site = D.SITES[0]
	c.plan = {"plan_id": "test_outpost"}
	sim.contracts.list.append(c)
	sim.add_structure("hut", D.SITES[0] + Vector2(40, 0), true, "contract:%d" % c.id)
	sim.add_structure("hut", D.SITES[0] + Vector2(-40, 0), true, "contract:%d" % c.id)
	var huts: Array = sim.structures.filter(func(st): return st.type == "hut" and st.owner == "village")
	huts[0].built = false
	huts[1].built = false
	check(sim.residents_of(D.VILLAGE).size() > sim.beds_at(D.VILLAGE), "(the village is crowded: %d people, %d beds)" % [sim.residents_of(D.VILLAGE).size(), sim.beds_at(D.VILLAGE)])
	sim.time = D.DAY_LEN * 1 + 10.0
	sim.resettle_t = 0.0
	sim.tick(0.05)
	check(sim.residents_of(D.SITES[0]).is_empty(), "nobody moves to a settlement without a fire")
	var fire = sim.add_structure("bonfire", D.SITES[0] + Vector2(0, 40), true, "contract:%d" % c.id)
	check(sim.warm_at(D.SITES[0]), "(a fire burns at the settlement)")
	sim.resettle_t = 0.0
	sim.tick(0.05)
	var movers: Array = sim.residents_of(D.SITES[0])
	check(movers.size() == 1 and movers[0].job.get("type", "") == "move", "someone moves to the settlement across the river")
	check(sim.log_lines.any(func(e): return sim.settlement_name(c.site) in e["text"] and not "test_outpost" in e["text"]), "and the chronicle tells of it, by the settlement's name")
	for i in 3:
		sim.resettle_t = 0.0
		sim.tick(0.05)
	check(sim.residents_of(D.SITES[0]).size() <= sim.beds_at(D.SITES[0]), "but never more than its beds")
	check(sim.move_to(7) == null and sim.move_to(-1) == null, "a game master can't move a family to a settlement that isn't there")
	while sim.residents_of(D.SITES[0]).size() < sim.beds_at(D.SITES[0]):
		check(sim.move_to(1) != null, "a game master moves a family to an outpost with a free bed")
	check(sim.move_to(1) == null, "but not once its beds are taken")
	var back: int = sim.residents_of(D.VILLAGE).size()
	var free: bool = back < sim.beds_at(D.VILLAGE)
	for u in sim.residents_of(D.SITES[0]): sim.set_job(u, {}) # (they have arrived)
	sim.story.run([{"move_out": 0}], null)
	check(sim.residents_of(D.VILLAGE).size() == back + (1 if free else 0), "the story action moves a family home only if a bed is free there (%d people, %d beds, now %d)" % [back, sim.beds_at(D.VILLAGE), sim.residents_of(D.VILLAGE).size()])
	check(sim.places_summary()[1]["index"] == 1, "places_summary() names each settlement's index")
	# a finished contract's damaged building is its settlement's to rebuild
	var hut2 = sim.structures.filter(func(st): return st.type == "hut" and st.owner == "contract:%d" % c.id)[0]
	var settler = sim.residents_of(D.SITES[0])[0]
	hut2.built = false
	hut2.progress = hut2.work * 0.5
	check(sim.site_for(settler) == hut2, "an outpost's people rebuild its damaged hut, though a contract raised it")
	c.status = "executing"
	check(sim.site_for(settler) != hut2, "but not while the contract's own crew still works on it")
	c.status = "done"
	var villager = sim.residents_of(D.VILLAGE)[0]
	check(sim.site_for(villager) != hut2, "the village's people keep to the village's sites")
	sim.structures.erase(hut2) # (one hut: three beds)
	for u in sim.residents_of(D.SITES[0]).slice(3): u.home = D.VILLAGE
	# a crowded village gives its crowded outpost a home, and a fireless outpost its fire first
	var I = sim.improve
	while sim.residents_of(D.SITES[0]).size() < sim.beds_at(D.SITES[0]):
		var u = sim.residents_of(D.VILLAGE).filter(func(o): return o.title == "" and o.role == "")[0]
		u.home = D.SITES[0]
	check(I.outpost_to_grow() == D.SITES[0], "a full outpost with a fire is the one to grow (%d people, %d beds; the village %d)" % [sim.residents_of(D.SITES[0]).size(), sim.beds_at(D.SITES[0]), sim.residents_of(D.VILLAGE).size()])
	check(I.site_for({"structure": "hut", "at": "outpost"}).distance_to(D.SITES[0]) < 230, "its new home is laid out there")
	sim.structures.erase(fire)
	sim.buildings_changed()
	check(I.outpost_to_grow() == Vector2.INF, "an outpost without a fire doesn't grow")
	check(I.outpost_without("bonfire") == D.SITES[0], "it gets a fire first")

func test_folk() -> void:
	print("\n== Village life ==")
	var sim = _new_sim()
	for p in sim.predators: p.fled = true
	var F = sim.folk
	var kids: Array = sim.living().filter(func(u): return u.role == "child")
	check(kids.size() == 2, "the tribe starts with two children")
	for i in 100: sim.tick(0.05)
	check(kids.all(func(k): return k.job.is_empty() and k.act in ["Playing chase", "Playing at hunters"] or k.act.begins_with("Watching")), "children play instead of working (%s)" % ", ".join(kids.map(func(k): return k.act)))
	check(not sim.contracts.available_helpers(sim.unit_by_name("Panshi").id).any(func(o): return o.role == "child"), "children are never picked for a crew")
	# watching the grown-ups teaches a little
	var kid = kids[0]
	var w = sim.unit_by_name("Bai")
	sim.assign_gather(w, "wood")
	kid.watch_id = w.id
	kid.play = "watch"
	kid.idle_t = 50.0
	kid.pos = w.pos + Vector2(10, 5)
	var xp0: float = kid.skills["forage"]["xp"] + kid.skills["forage"]["lv"] * 1000
	for i in 40: F.play(kid, 0.05)
	check(kid.skills["forage"]["xp"] + kid.skills["forage"]["lv"] * 1000 > xp0, "a child watching someone gather learns a little foraging")
	# coming of age
	kid.born_t = sim.time - sim.folk.CHILD_DAYS * D.DAY_LEN - 1.0
	F.mood_t = 0.0
	F.update(0.05)
	check(kid.role == "" and kid.max_hp >= 40 and kid.memory.any(func(m): return "came of age" in m["text"]), "after %d days a child comes of age" % int(sim.folk.CHILD_DAYS))
	# mood sets the pace of work
	var u = sim.unit_by_name("Tuo")
	F.mood = 100.0
	var fast: float = sim.work_mul(u)
	F.mood = 0.0
	check(fast > sim.work_mul(u) * 1.15, "a joyful tribe works faster than a despairing one")
	F.mood = 60.0
	F.on_death()
	check(F.mood < 60.0 and F.sorrow > 0, "a death saddens the tribe")
	# arts: goods, painted homes, treasures
	var artist = sim.unit_by_name("Panshi")
	sim.set_job(artist, {})
	artist.pos = D.VILLAGE + Vector2(20, 20)
	var g0: float = sim.stock["goods"]
	var d0: int = F.decor_total()
	for k in 3:
		F.start_art(artist)
		for i in 600:
			sim.update_unit(artist, 0.05)
			if artist.job.is_empty(): break
	check(sim.stock["goods"] > g0 or F.decor_total() > d0, "idle hands make goods or paint the huts (goods %d, decorations %d)" % [sim.stock["goods"], F.decor_total()])
	var t0: int = F.treasures.size()
	var m0: float = F.mood_target()
	F._masterpiece(artist, "carve")
	check(F.treasures.size() == t0 + 1 and F.mood_target() > m0, "a masterpiece becomes a treasure of the tribe and lifts its mood")
	# festivals
	F.festivals = true
	F.season_seen = 999 # (as if the season just turned)
	F.update(0.05)
	sim.tick(0.05)
	check(sim.pending_event == "festival", "the season's turn brings a festival")
	var heron: Dictionary = sim.rivals.clans["heron"]
	heron["met"] = true
	heron["relation"] = 20.0
	var food0: float = sim.stock["food"]
	F.mood = 40.0
	sim.resolve_event("festival", 0)
	sim.paused = false
	check(sim.stock["food"] < food0 and F.festival_on() and F.mood >= 64.0, "a great festival costs food and lifts the mood")
	check(heron["relation"] > 20.0, "and friendly neighbours come to share it")
	for i in 20: sim.tick(0.05)
	check(sim.living().filter(func(o): return o.act == "Dancing at the festival").size() >= 4, "the tribe dances around the bonfire")
	F.festival_until = -1.0
	# trade trips
	var sim2 = _new_sim()
	for p in sim2.predators: p.fled = true
	var H: Dictionary = sim2.rivals.clans["heron"]
	H["met"] = true
	H["relation"] = 20.0
	sim2.stock["goods"] = 6.0
	var t = sim2.unit_by_name("Yan")
	sim2.set_job(t, {})
	var q: Dictionary = sim2.folk.quote("heron", "goods", 5)
	check(not q.is_empty() and q.values()[0] > sim2.folk.quote("heron", "wood", 5).get(q.keys()[0], 0), "crafted goods fetch more than plain wood")
	check(sim2.folk.send_trader(t, "heron", "goods", 5) == "" and t.role == "trader" and sim2.stock["goods"] == 1.0, "a trader sets out with our goods")
	var sells: String = H["sells"]
	var before: float = sim2.stock[sells]
	var rel0: float = H["relation"]
	var txp0: float = t.skills["trade"]["xp"] + t.lv("trade") * 1000.0
	var lead0: float = t.skills["combat"]["xp"] + t.lv("combat") * 1000.0
	sim2.time = D.DAY_LEN + 1.0
	for i in 2400:
		sim2.tick(0.05)
		if t.role == "": break
	check(t.role == "" and sim2.stock[sells] >= before + q.values()[0] and H["relation"] > rel0, "and comes home with their %s (relations %d → %d)" % [sells, rel0, H["relation"]])
	check(t.skills["trade"]["xp"] + t.lv("trade") * 1000.0 > txp0 and t.skills["combat"]["xp"] + t.lv("combat") * 1000.0 > lead0, "trading teaches Trade & Barter, and a little leadership")
	var novice = sim2.unit_by_name("Bai")
	var master = sim2.unit_by_name("Qiao")
	novice.skills["trade"]["lv"] = 0
	master.skills["trade"]["lv"] = 5
	var qn: int = sim2.folk.quote("heron", "wood", 20, novice).values()[0]
	var qm: int = sim2.folk.quote("heron", "wood", 20, master).values()[0]
	check(qm > qn, "a master trader (Silver Tongue) brings home more: %d vs %d" % [qm, qn])
	H["relation"] = -40.0
	check(sim2.folk.send_trader(t, "heron", "food", 20) != "", "no trading with a hostile clan")

func test_burials() -> void:
	print("\n== Burials ==")
	var sim = _new_sim()
	for p in sim.predators: p.fled = true
	check(sim.burial_ground() == null, "no burial ground before anyone dies")
	var d = sim.unit_by_name("Tuo")
	d.pos = D.VILLAGE + Vector2(120, 80)
	sim.kill_unit(d, null)
	sim.tick(0.05)
	var bg = sim.burial_ground()
	check(bg != null and bg.pos.distance_to(D.VILLAGE) > 250, "the first death lays out a burial ground at the village edge")
	sim.time = 5.0
	for i in 30: sim.tick(0.05)
	var carrier = sim.unit_by_id(d.carrier_id)
	check(carrier != null and carrier.job.get("type", "") == "bury", "someone goes to fetch the body")
	for i in 1200:
		sim.tick(0.05)
		if d.buried: break
	check(d.buried and bg.graves.size() == 1 and not bg.graves[0]["lost"], "the body is carried to the burial ground and buried (%s)" % (carrier.act if carrier else "-"))
	check(d.pos.distance_to(bg.pos) < 60, "the grave lies inside the burial ground")
	check(carrier.memory.any(func(m): return "Tuo" in m["text"]), "the gravedigger remembers it")
	check(carrier.job.get("type", "") != "bury", "and goes back to their day")
	var line: Dictionary = sim.log_lines.filter(func(e): return "laid to rest" in e["text"])[0]
	check(line["who"].size() == 1 and line["who"][0]["id"] == d.id and line["who"][0]["name"] in line["text"], "the chronicle line knows who it is about (its name becomes a link)")
	# far from home, a body is lost to the wild after a day
	var f = sim.unit_by_name("Alie")
	f.pos = Vector2(D.W - 100, D.H - 100)
	sim.kill_unit(f, null)
	for i in 40: sim.tick(0.05)
	check(not f.buried and f.carrier_id < 0, "nobody walks to the far end of the land for a body")
	sim.time += D.DAY_LEN
	for i in 40: sim.tick(0.05)
	check(f.buried and bg.graves.size() == 2 and bg.graves[1]["lost"], "after a day the lost one gets a name-stone")

func test_endgames() -> void:
	print("\n== Alliances, vassals, endings ==")
	var sim = _new_sim()
	var R = sim.rivals
	for id in ["ochre", "heron"]: R.clans[id]["met"] = true
	R.pending.clear()
	sim.techs["fire"] = true
	var heron: Dictionary = R.clans["heron"]
	var ochre: Dictionary = R.clans["ochre"]
	var envoy = sim.unit_by_name("Linghe")
	var ally: Dictionary = R.empty_terms()
	ally["treaty"] = "alliance"
	ally["days"] = 40
	heron["relation"] = 10.0
	check(R.deal_value("heron", ally, envoy) < -100, "strangers won't swear an alliance")
	heron["relation"] = 45.0
	check(R.deal_value("heron", ally, envoy) > -60, "trusted neighbours will consider it")
	R.seal(envoy, "heron", ally, 0)
	check(R.stance("heron") == "Allied" and R.at_peace("heron") and R.allies() == ["heron"], "an alliance is sworn")
	var ins0: float = sim.evo.insight_frac("pottery")
	heron["share_day"] = 0
	R._treaties(heron)
	check(sim.evo.insight_frac("pottery") > ins0, "allies share what they know")
	# call to arms
	var called := false
	for i in 40:
		heron["call_t"] = 0.0
		heron["share_day"] = 0
		R._daily_bonds(heron)
		if "call_heron" in R.pending:
			called = true
			break
	check(called and heron["call_target"] == "ochre", "allies call us to war against their enemies")
	R.pending.clear()
	sim._fire_event("call_heron")
	var d: Dictionary = sim.event_def("call_heron")
	check(d["options"].size() == 3, "join, send gifts, or refuse")
	var res: Dictionary = sim.resolve_event("call_heron", 0)
	check(res.get("open_war", "") == "ochre", "joining opens a war contract against their enemy")
	# allies fight beside us
	var u = sim.unit_by_name("Alie")
	var bp: Dictionary = sim.contracts.sanitize({"kind": "war", "target": "ochre", "objective": "break", "crew_size": 3}, {"kind": "war"}, u)["blueprint"]
	var c = sim.contracts.create(bp, u, "war")
	ochre["warriors"] = 4
	var n: int = R.defend("ochre", c)
	check(c.flags.get("allies", "") == "heron" and n == 5, "allied spears mean fewer defenders (%d)" % n)
	# submission
	ochre["warriors"] = 0
	R.war_spoils("ochre", "break", c)
	check("submit_ochre" in R.pending, "a beaten clan may bend the knee")
	R.pending.clear()
	d = sim.event_def("submit_ochre")
	check(d["options"].size() == 4, "accept, demand more, spare them, or take them in")
	sim.resolve_event("submit_ochre", 0)
	check(R.stance("ochre") == "Vassal" and R.at_peace("ochre"), "the Red Ochre become our vassals")
	var food0: float = sim.stock["food"]
	ochre["share_day"] = 0
	R._treaties(ochre)
	check(sim.stock["food"] == food0 + 3, "vassals pay tribute every day")
	# conquest needs every clan
	sim.legacy.update(1.1)
	check(sim.legacy.pending == "", "no victory while a clan is free")
	heron["treaties"].clear()
	heron["vassal"] = 3
	for id in R.clans: # the far clans too
		if R.clans[id]["vassal"] == 0: R.clans[id]["vassal"] = 1
	sim.legacy.check_t = 0.0
	sim.legacy.update(0.1)
	check(sim.legacy.pending == "victory_conquest", "every clan a vassal: victory by conquest")
	sim.pending_event = ""
	sim.check_events()
	check(sim.pending_event == "victory_conquest" and sim.paused, "the ending pauses the game")
	var ctx: Dictionary = sim.legacy.saga_ctx("conquest")
	var saga: String = sim.legacy.saga_offline(ctx)
	print("   ", saga.replace("\n", " / ").left(300))
	check(not ctx["great_deeds"].is_empty() and saga.length() > 80, "the storyteller has deeds to tell")
	var end: Dictionary = sim.resolve_event("victory_conquest", 0)
	check(not end["restart"] and sim.legacy.achieved.has("conquest"), "the chronicle can go on after victory")
	var unity: Dictionary = sim.legacy.progress()[1]
	check(not unity["conds"][0]["done"], "unity needs alliances, not vassals")
	# defeat
	var sim2 = _new_sim()
	for o in sim2.living(): sim2.kill_unit(o, null)
	sim2.legacy.update(1.1)
	check(sim2.legacy.pending == "defeat", "when the last of us dies, the chronicle ends")
	check(sim2.event_def("defeat")["options"].size() == 1 and sim2.resolve_event("defeat", 0)["restart"], "defeat can only begin anew")

func test_mapgen() -> void:
	print("\n== Random maps ==")
	for size in MapGen.SIZE_ORDER:
		var n: int = MapGen.max_tribes(size)
		var t0 := Time.get_ticks_msec()
		MapGen.generate(size, n, 4242)
		var sz: Dictionary = MapGen.SIZES[size]
		check(D.W == sz["w"] and D.H == sz["h"] and D.RIVALS.size() == n and D.MAP["kind"] == "random", "%s map: %dx%d with %d clans, %d rivers, %d fords (%d ms)" % [size, D.W, D.H, n, D.RIVERS.size(), D.FORDS.size(), Time.get_ticks_msec() - t0])
		var ok := true
		for c in D.RIVALS:
			var p: Vector2 = c["pos"]
			if p.x < 300 or p.y < 300 or p.x > D.W - 300 or p.y > D.H - 300 or p.distance_to(D.VILLAGE) < 700 or D.river_dist(p) < 250: ok = false
			for o in D.RIVALS:
				if o != c and p.distance_to(o["pos"]) < 500: ok = false
		check(ok, "%s map: clans spread out, inside the map, clear of home and the water" % size)
		# every clan, landmark and site can be walked to from the village, over the fords
		var reach := true
		for p in D.RIVALS.map(func(c): return c["pos"]) + D.LANDMARKS.map(func(l): return l["pos"]) + D.SITES:
			var path: Array = D.route(D.VILLAGE, p)
			var at := D.VILLAGE
			for q in path:
				if not D.same_side(at, q) and D.ford_at((at + q) / 2.0) < 0 and D.ford_at(at) < 0: reach = false
				at = q
		check(reach, "%s map: every clan, landmark and site is reachable over the fords" % size)
		check(D.LANDMARKS.size() >= 8 and D.LANDMARKS.any(func(l): return l["kind"] == "den") and D.LANDMARKS.any(func(l): return l["kind"] == "grove" and l["pos"].distance_to(D.VILLAGE) < 1600), "%s map: %d landmarks from the templates, dens and an early grove" % [size, D.LANDMARKS.size()])
		check(D.TRIBE.size() == 9 and D.SCRIPT.is_empty() and not D.SITES.is_empty() and D.river_dist(D.VILLAGE) > 400 and D.river_dist(D.VILLAGE) < 1100, "%s map: a random tribe by the water, no scripted events, %d frontier sites" % [size, D.SITES.size()])
	var many := 0
	for s in 6:
		MapGen.generate("huge", 8, 900 + s)
		if D.RIVERS.size() > 1 and D.REGIONS.size() > 2: many += 1
	check(many > 0, "huge maps can have several rivers dividing the land (%d of 6)" % many)
	MapGen.generate("standard", 4, 77)
	var first: Array = D.RIVALS.map(func(c): return [c["id"], c["pos"]])
	var lm1: Array = D.LANDMARKS.map(func(l): return l["pos"])
	var tribe1: Array = D.TRIBE.map(func(u): return u["name"])
	MapGen.generate("standard", 4, 77)
	check(first == D.RIVALS.map(func(c): return [c["id"], c["pos"]]) and lm1 == D.LANDMARKS.map(func(l): return l["pos"]) and tribe1 == D.TRIBE.map(func(u): return u["name"]), "the same seed makes the same map and tribe")
	MapGen.generate("standard", 4, 78)
	check(first != D.RIVALS.map(func(c): return [c["id"], c["pos"]]), "another seed makes another map")
	MapGen.generate("small", 2, 5)
	var sim = _new_sim()
	var owners := {}
	for st in sim.structures: owners[st.owner] = true
	check(owners.size() == 3 and sim.units.size() >= 10 and sim.landmarks.size() == D.LANDMARKS.size(), "a game starts on a random map (2 clan villages)")
	check(sim.nodes.filter(func(n): return n.kind == "tree").size() > 150, "the random land is forested")
	check(sim.units.any(func(u): return u.job.get("type", "") == "ritual") and sim.units.any(func(u): return u.job.get("type", "") == "gather"), "the random tribe gets to work by temperament")
	for i in 400: sim.tick(0.05)
	check(sim.story.triggers.is_empty() and not sim.flags.has("flood"), "the random map runs, with no scripted events")
	# a settlement contract on a random map goes to one of its sites, wherever that is
	sim.scripted_ambush = false
	var u = sim.living().filter(func(o): return o.role == "")[0]
	var ctx: Dictionary = sim.contracts.negotiation_ctx(u, "Found a new settlement on the frontier", {}, false)
	var san: Dictionary = sim.contracts.sanitize(Persona.propose(ctx)["blueprint"], {}, u)
	var c = sim.contracts.create(san["blueprint"], u, "Found a new settlement on the frontier")
	check(c.site == D.SITES[0] and ctx["env"]["target_area"] != "", "the frontier site comes from the map: %s" % ctx["env"]["target_area"])
	# the leader only knows what the tribe has seen: no river or ford they never found
	var sim3 = _new_sim()
	var far_site: Vector2 = D.SITES.filter(func(s): return not sim3.is_explored(s)).front() if D.SITES.any(func(s): return not sim3.is_explored(s)) else D.SITES[0]
	var env3: Dictionary = sim3.contracts.env_data(far_site)
	var said: String = str(env3["target_area"]) + str(env3["river"]) + str(env3["timber"])
	check(not sim3.is_explored(far_site) and not said.contains("river") and not said.contains("ford") and not env3["explored"], "an unseen site is described as unknown land: %s" % env3["target_area"])
	var u3 = sim3.living().filter(func(o): return o.role == "")[0]
	var ctx3: Dictionary = sim3.contracts.negotiation_ctx(u3, "Found a new settlement on the frontier", {}, false)
	var speech: String = Persona.propose(ctx3)["speech"]
	print("   ", speech)
	check(not speech.contains("river") and not speech.contains("ford") and not speech.contains("across"), "and the leader doesn't talk of crossing it")
	sim3.fog_enabled = false # once the land is known, the crossing is too
	var across: Array = D.SITES.filter(func(s): return not D.home_side(s))
	if not across.is_empty():
		check(sim3.contracts.site_area(across[0]).contains("ford"), "a known site over known water says how to get there: %s" % sim3.contracts.site_area(across[0]))
	Scenarios.apply()
	check(D.W == 6400.0 and D.RIVALS.size() == 6 and D.MAP["kind"] == "scenario", "back to the scenario map")

func test_water() -> void:
	print("\n== Rivers, fords and routes ==")
	Scenarios.apply()
	# Compare the cell shortcut with exact geometry on cell edges, along
	# the banks and beyond the map where the nearest-cell lookup clamps.
	var matches := true
	for x in range(-1, int(D.W) + 41, 40):
		for y in range(-1, int(D.H) + 41, 40):
			for offset in [Vector2.ZERO, Vector2(20, 20), Vector2(39, 1)]:
				var point: Vector2 = Vector2(x, y) + offset
				if D.in_river(point) != (D.river_dist(point) < D.RIVER_HALF): matches = false
	check(matches, "water cell shortcuts agree with exact river geometry")
	var f: Dictionary = D.FORDS[0]
	var east: Vector2 = D.SITES[0]
	check(D.REGIONS.size() == 2 and not D.same_side(D.VILLAGE, east), "one river splits the scenario map in two")
	var path: Array = D.route(D.VILLAGE, east)
	check(path.size() == 3 and path[0].distance_to(f["p"]) < 120 and path[1].distance_to(f["p"]) < 120, "the way across goes over the ford")
	check(D.route(D.VILLAGE, D.VILLAGE + Vector2(-300, 100)).size() == 1, "on the same side, walk straight")
	check(D.is_water(f["p"] + f["t"] * 200.0) and not D.is_water(f["p"]) and D.in_river(f["p"]), "the ford is shallow, the rest deep")
	var sh: Vector2 = D.shore(f["p"] + f["t"] * 200.0, 8.0)
	check(not D.in_river(sh) and D.river_dist(sh) > D.RIVER_HALF, "shore() steps out of deep water")
	# a two-river map: a tributary splits one side, and there is a way everywhere
	D.W = 4000.0
	D.H = 3000.0
	var main := PackedVector2Array()
	var trib := PackedVector2Array()
	for k in 112: main.append(Vector2(2000, -80 + k * 30))
	for k in 70: trib.append(Vector2(-80 + k * 30, 1500))
	D.set_water([main, trib], [Vector2(2000, 700), Vector2(2000, 2300), Vector2(1000, 1500)])
	check(D.REGIONS.size() == 3, "a main river and a tributary make three stretches of land")
	var p2: Array = D.route(Vector2(500, 500), Vector2(3500, 2500))
	check(p2.size() == 3, "routes find the ford to the far side")
	var p3: Array = D.route(Vector2(500, 500), Vector2(500, 2500))
	check(p3.size() == 3 and p3[0].distance_to(Vector2(1000, 1500)) < 120, "the tributary ford joins the two western lands")
	D.set_water([main, trib], [Vector2(2000, 700), Vector2(2000, 2300)])
	var p4: Array = D.route(Vector2(500, 500), Vector2(500, 2500))
	check(p4.size() == 5, "without it, the way goes round over both main fords (%d legs)" % p4.size())
	Scenarios.apply()


func test_inventions() -> void:
	print("\n== Everyday inventions and achievements ==")
	var sim = _new_sim()
	var inv = sim.inv
	var u = sim.unit_by_name("Tuo")
	var cap0: int = sim.food_cap()
	for i in 300: sim.evo.practice(u, "berry", 1.0)
	check(inv.frac("digging_stick") >= 1.0 and not inv.has("digging_stick"), "foraging builds toward the digging stick")
	for i in 200:
		sim.tick(0.05)
		if inv.has("digging_stick"): break
	for i in 400:
		inv.update(2.1)
		if inv.has("digging_stick"): break
	check(inv.has("digging_stick") and inv.known["digging_stick"]["by"] == "Tuo", "the forager who practised most invents it")
	check(inv.gather_mult("bush", "berry") > 1.2, "berries are gathered faster with it")
	check(u.memory.any(func(m): return m["text"].contains("Digging Stick")), "the inventor remembers it")
	# needs gate the practice: no fishhook before fish is found
	for i in 100: sim.evo.practice(u, "hunt", 1.0)
	check(inv.frac("fish_hook") == 0.0 and inv.frac("moss_dressing") > 0.9, "a fishhook needs a fishing ground first")
	inv.discover("baskets", u)
	inv.discover("carrying_frame", u)
	inv.discover("bone_needle", u)
	check(sim.food_cap() == cap0 + 30 and sim.carry_cap(u) == 13, "baskets store more food, carrying frames carry more")
	sim.hz.level = "normal"
	check(inv.cold_mult() < 1.0, "bone needles make warmer clothes")
	var kinds: Array = inv.feats.map(func(f): return f["kind"])
	check(kinds.count("invention") == 4, "each invention is an achievement")
	sim.discover_find("fish", u, u.pos)
	sim.evo.breakthrough("fire", u)
	kinds = inv.feats.map(func(f): return f["kind"])
	check(kinds.has("find") and kinds.has("wisdom"), "finds and wisdom are achievements too")
	check(sim.evo.world_ctx()["everyday_inventions"].size() == 4, "the personas know the tribe's inventions")

func test_cultures() -> void:
	print("\n== Culture packs ==")
	Cultures.load_all(true)
	check(Cultures.problems.is_empty(), "every culture pack loads without errors %s" % str(Cultures.problems))
	check(Cultures.ids().has("huaxia") and Cultures.ids().size() >= 3, "the packs are found: %s" % ", ".join(Cultures.ids()))
	for id in Cultures.ids():
		var errs: Array = Cultures.validate(Cultures.by_id(id))
		check(errs.is_empty(), "%s passes validation %s" % [id, str(errs)])
	# the validator explains what is wrong
	var bad := {"id": "bad pack", "name": "X", "desc": "Y", "colour": 1,
		"inventions": [{"id": "axe", "name": "Axe", "desc": "d", "practice": {"juggling": 5}, "effects": [{"stat": "luck", "mul": 2}]},
			{"id": "moss_dressing", "name": "Dup", "desc": "d", "practice": {"hunt": 5}, "needs": {"techs": ["steam"]}}],
		"events": [{"id": "e", "title": "T", "text": "t", "when": {"moon": 1}, "options": [{"label": "a"}], "do": [{"invent": "nothing"}]}],
		"people": [{"id": "p", "name": "P", "desc": "d", "as": "god"}]}
	var errs: Array = Cultures.validate(bad)
	var all := "\n".join(errs)
	for want in ["unknown key 'colour'", "plain identifier", "unknown practice 'juggling'", "unknown stat 'luck'", "id 'moss_dressing' is already used",
			"unknown id 'steam'", "unknown condition 'moon'", "at least 2 options", "unknown invention 'nothing'", "as must be one of"]:
		check(all.contains(want), "the validator reports: " + want)
	# base effects are unchanged by the data-driven refactor
	Cultures.reset()
	var sim = _new_sim()
	var u = sim.unit_by_name("Tuo")
	check(not sim.cult.on() and sim.inv.mul("heal") == 1.0, "no culture: the base game")
	sim.inv.discover("moss_dressing", u)
	sim.inv.discover("smoking_rack", u)
	sim.inv.discover("salt_curing", u)
	check(is_equal_approx(sim.inv.heal_mult(), 1.4) and is_equal_approx(sim.inv.spoil_mult(), 0.56), "invention effects come from data (heal x1.4, spoil x0.7x0.8)")
	var spd0: float = sim.unit_speed(u)
	u.hp = u.max_hp * 0.2
	var slow: float = sim.unit_speed(u)
	sim.inv.discover("bone_setting", u)
	check(slow < spd0 and is_equal_approx(sim.unit_speed(u), spd0), "bone setting: the badly hurt are not slowed (steady)")
	# a culture adds its inventions, foods, finds and bloodlines
	Cultures.apply("huaxia")
	check(D.CULTURE["id"] == "huaxia" and D.INVENTIONS.any(func(d): return d["id"] == "leisi") and D.INVENTIONS.any(func(d): return d["kind"] == "food"), "Huaxia brings its inventions and foods")
	check(D.FINDS.has("mulberry") and D.FINDS["mulberry"]["look"] == "yarrow", "and its finds (drawn like a base find)")
	check(D.CHOSEN.size() == 3 and D.CHOSEN[0]["label"] == "Hou Yi the Archer", "and the Chosen One's bloodlines")
	sim = _new_sim()
	var cu = sim.cult
	check(cu.on() and sim.nodes.any(func(n): return n.kind == "mulberry"), "the culture's finds are placed on the map")
	u = sim.unit_by_name("Linghe")
	sim.inv.discover("leisi", u)
	sim.inv.discover("fuxi_net", u)
	sim.inv.discover("fish_hook", u)
	check(is_equal_approx(sim.inv.mul("yield", "farm_plot"), 1.25) and is_equal_approx(sim.inv.mul("yield", "fishing_dock"), 1.0), "yield effects apply to their structure only")
	check(is_equal_approx(sim.inv.gather_mult("fish", "hunt"), 1.3 * 1.4) and is_equal_approx(sim.inv.gather_mult("bush", "berry"), 1.0), "gather effects stack on their kind only")
	# a chronicle event: tracks in the mud
	sim.inv.discover("knotted_cords", u)
	sim.evo.era = 2
	while sim.living().size() < 10: sim.units.append(sim.folk.make_child("Kesh", null))
	var ins0: float = sim.evo.insight["code"]
	cu.update(1.1)
	check(cu.fired.has("bird_tracks") and sim.evo.insight["code"] > ins0, "a chronicle event fires when its conditions hold (insight into Tribal Code)")
	check(sim.log_lines.any(func(l): return l["text"].contains("Tracks in the Mud")), "and is written in the log")
	# a dilemma: ten suns, after a drought
	cu.on_event("drought")
	sim.time = D.DAY_LEN * 4.0 + 5.0
	for i in 3000:
		cu.update(1.1)
		if not cu.pending.is_empty(): break
	check(cu.pending.has("culture:ten_suns"), "a dilemma waits once its conditions hold and its chance comes up")
	sim.check_events()
	check(sim.pending_event == "culture:ten_suns" and sim.paused, "it pauses the game like any event")
	var ev: Dictionary = sim.event_def(sim.pending_event)
	check(ev["options"].size() == 3 and ev["options"][0]["desc"].contains("20"), "its options show their costs")
	sim.stock["food"] = 50.0
	var dev0: float = sim.devotion
	var res: Dictionary = sim.resolve_event("culture:ten_suns", 0)
	check(sim.stock["food"] == 30.0 and sim.devotion > dev0 and res["text"].contains("gentle sun"), "choosing pays the cost, runs the actions and tells the outcome")
	# folk tales: told by the fire at night, once each
	sim.time = floor(sim.time / D.DAY_LEN) * D.DAY_LEN + D.DAY_LEN * 0.8
	cu.tale_day = -1
	cu.update(1.1)
	check(cu.told.size() == 1, "a tale is told at night")
	var first: String = cu.told.keys()[0]
	cu.update(1.1)
	check(cu.told.size() == 1, "only one tale a night")
	check(cu.told[first]["by"] == sim.best_unit("lore", false).name, "the best keeper of lore tells it")
	check(sim.evo.world_ctx().has("tales_we_tell") and sim.evo.world_ctx()["tales_we_tell"].size() == 1, "personas know the tales that were told")
	cu.on_event("earthquake")
	cu.update(1.1)
	check(cu.told.has("nuwa_sky"), "an event can tell a tale (an earthquake: Nüwa mends the sky)")
	var b0: int = cu.boons.size()
	cu.tell("shennong_herbs")
	check(cu.boons.size() == b0 + 1 and sim.inv.mul("sick") > 1.0, "a tale can leave a lasting boon")
	# people: a wanderer joins, the chosen one comes from the culture
	var n0: int = sim.living().size()
	cu.join("yidi")
	check(sim.living().size() == n0 + 1 and sim.unit_by_name("Yi Di") != null and cu.joined.has("yidi"), "a wanderer joins the tribe")
	check(sim.event_def("chosen")["options"][1]["label"] == "Yu the Flood-Tamer", "the Chosen One's bloodlines come from the culture")
	sim.resolve_event("chosen", 0)
	check(cu.joined.has("houyi") and sim.unit_by_name("Hou Yi").hero, "and the one born is known to the Heritage panel")
	var codex: Array = cu.codex()
	var people: Dictionary = codex.filter(func(sec): return sec["section"] == "people")[0]
	check(people["entries"].filter(func(e): return e["known"]).size() >= 8, "the Heritage panel lists ancestors, the joined and the chosen")
	check(codex.any(func(sec): return sec["entries"].any(func(e): return e["history"] == "legend" and e["source"] != "")), "entries carry their history and source")
	# a random map: the tribe takes the culture's names, led by its founders
	for id in Cultures.ids():
		var c: Dictionary = Cultures.by_id(id)
		if not c.has("tribe_names") or not c.get("people", []).any(func(p): return p.get("as", "") == "founder"): continue
		Cultures.apply(id)
		MapGen.generate("small", 2, 7)
		var rs = _new_sim()
		var founders: Array = c["people"].filter(func(p): return p.get("as", "") == "founder")
		check(founders.all(func(p): return rs.unit_by_name(p["name"]) != null), "%s: the founders lead the random tribe" % id)
		check(rs.living().filter(func(x): return x.role == "").all(func(x): return x.name in c["tribe_names"] or founders.any(func(p): return p["name"] == x.name)), "%s: the others bear the culture's names" % id)
		break
	Cultures.reset()
	Scenarios.apply()

func test_flood_deer() -> void:
	print("\n== Deer and the spring flood ==")
	var sim = _new_sim()
	var deer: Array = sim.nodes.filter(func(n): return n.kind == "deer")
	var d = deer[0]
	var c: Vector2 = D.nearest_river_point(D.VILLAGE + Vector2(0, 600))
	var out: Vector2 = (D.VILLAGE + Vector2(0, 600) - c).normalized()
	d.pos = c + out * (D.RIVER_HALF + 50.0)
	d.bank = D.region_at(d.pos)
	check(sim.nat.flood_half() == D.RIVER_HALF, "no flood: the river is its usual width")
	sim.nat.flood_left = 40.0
	check(D.river_dist(d.pos) < sim.nat.flood_half(), "the flood covers the deer's meadow")
	for i in 100: sim.tick(0.05)
	check(D.river_dist(d.pos) >= sim.nat.flood_half(), "the deer bounds out of the floodwater (%d from the river, water to %d)" % [D.river_dist(d.pos), sim.nat.flood_half()])
	var far: Array = sim.nodes.filter(func(n): return n.kind == "deer" and D.river_dist(n.pos) < INF)
	for i in 200: sim.tick(0.05)
	check(far.all(func(n): return D.river_dist(n.pos) >= sim.nat.flood_half() - 1.0), "no deer wades into the flood")

## People keep out of the spring flood as out of the river (nat.flooded()): a walk along the
## bank keeps to the water's edge, a place under it is reached from its edge, someone it caught
## wades out, someone bound across waits at its edge, and nobody gathers under it.
func test_flood_walk() -> void:
	print("\n== Nobody walks under the spring flood ==")
	var sim = _new_sim()
	sim.nat.flood_left = 40.0
	var half: float = sim.nat.flood_half()
	check(half > D.RIVER_HALF + 50.0 and sim.nat.flooded(_by_river(0, D.RIVER_HALF + 30.0)) and not sim.nat.flooded(_by_river(0, half + 20.0)), "the flood covers the near bank (water to %d)" % half)
	var u = sim.unit_by_name("Tuo")
	var worst := INF
	# along the bank
	u.pos = _by_river(-350, half + 30.0)
	var b: Vector2 = _by_river(350, half + 30.0)
	sim.set_dest(u, b)
	for i in 600:
		if sim.step_move(u, 0.05, sim.unit_speed(u)): break
		worst = minf(worst, D.river_dist(u.pos))
	check(worst >= half - 2.0 and u.pos.distance_to(b) < 5.0, "a walk along the bank keeps out of the water (nearest %d, water to %d) and gets there" % [worst, half])
	# to a place under the water
	sim.set_dest(u, _by_river(350, D.RIVER_HALF + 20.0))
	worst = INF
	for i in 400:
		if sim.step_move(u, 0.05, sim.unit_speed(u)): break
		worst = minf(worst, D.river_dist(u.pos))
	check(worst >= half - 2.0, "a place under the water is reached from its edge (nearest %d)" % worst)
	# caught by it
	u.pos = _by_river(0, D.RIVER_HALF + 25.0)
	sim.set_dest(u, _by_river(300, D.RIVER_HALF + 25.0))
	for i in 200: sim.step_move(u, 0.05, sim.unit_speed(u))
	check(D.river_dist(u.pos) >= half - 1.0, "someone the water rose round wades out of it (%d from the river)" % D.river_dist(u.pos))
	# bound across
	u.pos = _by_river(0, half + 60.0)
	var across: Vector2 = _by_river(0, -(half + 60.0))
	check(not D.same_side(u.pos, across), "a place across the river")
	sim.set_dest(u, across)
	worst = INF
	for i in 400:
		sim.step_move(u, 0.05, sim.unit_speed(u))
		worst = minf(worst, D.river_dist(u.pos))
	check(worst >= half - 2.0 and D.same_side(u.pos, _by_river(0, half + 60.0)), "someone bound across waits at the water's edge (nearest %d)" % worst)
	# gathering
	var bush = sim.nodes_of("food").filter(func(n): return n.kind == "bush")[0]
	bush.pos = _by_river(0, D.RIVER_HALF + 30.0)
	sim._cache_nodes_key = []
	var picked = sim.find_node("food", bush.pos, -1, 60.0, ["bush"])
	check(picked != bush, "nobody is sent to gather under the water")
	sim.nat.flood_left = 0.0
	check(sim.find_node("food", bush.pos, -1, 60.0, ["bush"]) == bush, "and once it falls back, the bush is there to pick")
	# caught standing: the risen water wades out whoever stands in it, errand or no errand
	sim.hz.level = "normal" # (the flood ticks with the hazards on)
	sim.nat.flood_left = 40.0
	var v = sim.unit_by_name("Shan")
	v.pos = _by_river(150, D.RIVER_HALF + 30.0)
	sim.set_job(v, {"type": "move", "to": v.pos, "hold": true}) # (standing still, no path)
	sim.tick(0.05)
	check(v.job.get("flee", false), "someone caught standing in the risen water drops what they do and runs for high ground")
	for i in 600:
		sim.tick(0.05)
		if D.river_dist(v.pos) >= half + 10.0: break
	check(D.river_dist(v.pos) >= half - 2.0, "and wades out of the water (%d from the river, water to %d)" % [D.river_dist(v.pos), half])
	sim.nat.flood_left = 0.0

func test_dry_beds() -> void:
	print("\n== Nobody sleeps in the water ==")
	var sim = _new_sim()
	sim.structures = sim.structures.filter(func(st): return not st.type in sim.SHELTERS and st.type != "bonfire") # (no beds: camp in the open)
	var u = sim.unit_by_name("Tuo")
	var c: Vector2 = D.nearest_river_point(D.VILLAGE + Vector2(0, 400))
	var out: Vector2 = (D.VILLAGE + Vector2(0, 400) - c).normalized()
	u.pos = c + out * (D.RIVER_HALF + 8.0)
	u.job = {}
	sim.time = floor(sim.time / D.DAY_LEN) * D.DAY_LEN + D.DAY_LEN * 0.8
	for i in 200: sim.update_unit(u, 0.05)
	check(D.river_dist(u.pos) >= D.RIVER_HALF + 30.0, "someone caught at the riverbank at night beds down away from the water (%d)" % D.river_dist(u.pos))
	sim.nat.flood_left = 40.0
	for i in 400: sim.update_unit(u, 0.05)
	check(D.river_dist(u.pos) >= sim.nat.flood_half(), "when the flood rises, the sleeper gets up and moves out of it (%d, water to %d)" % [D.river_dist(u.pos), sim.nat.flood_half()])
	check(u.sleeping or u.act == "Keeping watch" or u.act == "Going to sleep", "and settles down again (%s)" % u.act)

func test_beds_in_reach() -> void:
	print("\n== Everyone has a bed of their own ==")
	var sim = _new_sim()
	sim.structures = sim.structures.filter(func(st): return not st.type in sim.SHELTERS) # (only the huts below)
	sim.buildings_changed()
	for o in sim.units: o.home_id = -1
	var u = sim.unit_by_name("Tuo")
	sim.fam.ensure()
	var far: float = sim.BED_FAR
	var dir := Vector2.ZERO
	for d in [Vector2(-1, 0), Vector2(0, -1), Vector2(1, 0), Vector2(0, 1), Vector2(-0.7, -0.7), Vector2(0.7, -0.7)]:
		var ok := true
		for k in [0.3, 0.5, 1.0, 1.3, 1.6, 1.9, 1.95]:
			var q: Vector2 = D.VILLAGE + d * far * k
			if D.is_water(q) or D.region_at(q) != D.region_at(D.VILLAGE): ok = false
		if ok:
			dir = d
			break
	check(dir != Vector2.ZERO, "found dry land out from the village for the test")
	# a free bed at the far edge of a spread-out settlement is theirs to walk to
	var edge = sim.add_structure("hut", D.VILLAGE + dir * far * 1.9, true)
	sim.buildings_changed()
	u.pos = D.VILLAGE + dir * far * 0.3
	sim.pick_bed(u)
	check(u.bed_id == edge.id and u.home_id == edge.id, "a bed at the far edge of their settlement becomes their home (bed %d, hut %d at %d)" % [u.bed_id, edge.id, int(edge.pos.distance_to(u.pos))])
	sim.wake(u)
	# the next night they go back to the same bed, though a nearer one stands empty
	var nearer = sim.add_structure("hut", D.VILLAGE + dir * far * 0.5, true)
	sim.buildings_changed()
	sim.pick_bed(u)
	check(u.bed_id == edge.id, "they sleep in the same bed every night, not the nearest free one (bed %d, home %d, nearer %d)" % [u.bed_id, edge.id, nearer.id])
	sim.wake(u)
	# their family gets a home of its own with room: they move into it
	nearer.household = u.family_id
	sim.pick_bed(u)
	check(u.bed_id == nearer.id and u.home_id == nearer.id, "they move into their family's own home when it has room (bed %d, own %d)" % [u.bed_id, nearer.id])
	sim.wake(u)
	# away from home at nightfall they don't take another's bed, even a free one: they camp
	u.pos = edge.pos + dir * 20.0
	sim.pick_bed(u)
	check(u.bed_id < 0 and u.bed_pos != null and u.home_id == nearer.id, "away from home they sleep out, beside a free hut, and keep their home (bed %d, home %d)" % [u.bed_id, u.home_id])
	sim.wake(u)
	u.pos = D.VILLAGE + dir * far * 0.3
	# a full home takes nobody new
	for i in int(D.STRUCTURES["hut"]["cap"]) - 1:
		var o = sim.living()[i + 1] if sim.living()[i + 1] != u else sim.living()[i + 2]
		o.home_id = nearer.id
	var w = sim.living().filter(func(o): return o.home_id < 0 and o != u)[0]
	w.family_id = u.family_id
	w.pos = u.pos
	sim.pick_bed(w)
	check(w.home_id != nearer.id, "a full home takes no one more (home %d)" % w.home_id)
	sim.wake(w)

func test_feat_details() -> void:
	print("\n== Achievements carry their story ==")
	var sim = _new_sim()
	var got: Array = []
	sim.feat_added.connect(func(f): got.append(f))
	var u = sim.unit_by_name("Tuo")
	sim.inv.discover("moss_dressing", u)
	check(got.size() == 1 and got[0]["kind"] == "invention", "a new first is announced (for the HUD to celebrate)")
	check(got[0]["desc"].contains("40%") and got[0]["at"] == u.pos and got[0]["who"] == "Tuo", "with what it means, who did it and where")
	sim.discover_find("salt", u, u.pos + Vector2(30, 0))
	check(got.back()["kind"] == "find" and got.back()["at"] == u.pos + Vector2(30, 0) and got.back()["desc"] != "", "a find is pictured where it was found")
	sim.evo.adopt("peaceful_ways")
	check(got.back()["kind"] == "tradition" and got.back()["at"] == D.VILLAGE and got.back()["desc"] != "", "a tribe-wide first is pictured at the village")
	check(sim.inv.feats.size() == got.size(), "and every one is kept for the Achievements panel")

func test_help_and_carry() -> void:
	print("\n== Neighbours help; the dead are carried ==")
	var sim = _new_sim()
	var v = sim.unit_by_name("Tuo")
	var helpers: Array = sim.living().filter(func(o): return o != v and o.role == "")
	for i in helpers.size(): helpers[i].pos = v.pos + Vector2(60 + i * 15, 30)
	var t = sim.spawn_predator(v.pos + Vector2(12, 0), v.pos)
	t.hit_t = sim.time # (provoked: a saber-tooth stalks only the lone, but one just struck turns on whoever is near: hunt.lurks)
	for i in 60:
		sim.tick(0.05)
		if t.dead or t.fleeing: break
	var on_it: Array = sim.units.filter(func(o): return o != v and o.job.get("type", "") == "attack" and o.job.get("target_id", -1) == t.id)
	check(on_it.size() >= 1 or t.dead or t.fleeing, "when a beast attacks, the people nearby come to help (%d came)" % on_it.size())
	check(on_it.size() <= int(sim.react.responses("attacked")[0]["count"]) + 1, "but not the whole tribe")
	check(sim.living().filter(func(o): return o.role == "child" and o.job.get("type", "") == "attack").is_empty(), "children stay out of it")
	for i in 600:
		sim.tick(0.05)
		if t.dead or t.fled: break
	check(t.dead or t.fleeing or t.fled, "together they drive it off or kill it")
	# a burial: the body rides on the bearer's shoulders
	var sim2 = _new_sim()
	var dead = sim2.unit_by_name("Mo'er")
	sim2.kill_unit(dead, null)
	var carried := false
	for i in 4000:
		sim2.tick(0.05)
		var c = sim2.unit_by_id(dead.carrier_id) if dead.carrier_id >= 0 else null
		if c and c.job.get("phase", "") == "carry":
			for k in 10: sim2.tick(0.05) # (on its way)
			carried = c.job.get("phase", "") != "carry" or dead.pos.distance_to(c.pos) < 3.0
			break
	check(carried, "the body is carried by the bearer, not dragged behind")

func test_reactions() -> void:
	print("\n== People react to the world around them ==")
	# an earthquake: out from under the roofs, crouch, then back to work
	var sim = _new_sim()
	var u = sim.unit_by_name("Bai")
	var hut = sim.structures.filter(func(s): return s.type == "hut")[0]
	u.pos = hut.pos + Vector2(10, 10)
	sim.assign_gather(u, "wood")
	sim.nat.quake()
	check(u.job.get("type", "") == "cover" and u.resume_job.get("type", "") == "gather", "when the earth shakes, work stops: everyone takes cover (and remembers the work)")
	for i in 80: sim.tick(0.05)
	var clear: bool = sim.structures.filter(func(s): return s.built and s.type in sim.SHELTERS).all(func(s): return s.pos.distance_to(u.pos) > 60)
	check(clear and u.act == "Crouching in the open", "they run into the open, away from the huts (%s)" % u.act)
	for i in 300: sim.tick(0.05)
	check(u.job.get("type", "") == "gather", "when the shaking stops they go back to work (%s)" % u.job.get("type", ""))
	# lightning hurts someone: a neighbour comes to tend them
	var sim2 = _new_sim()
	var v = sim2.unit_by_name("Yan")
	for o in sim2.living():
		if o != v and o.role == "": o.pos = v.pos + Vector2(80, 40)
	sim2.nat._hit_person(v)
	var aiders: Array = sim2.units.filter(func(o): return o.job.get("type", "") == "aid" and o.job.get("victim", -1) == v.id)
	check(aiders.size() >= 1 and aiders.size() <= 2, "someone struck by lightning gets help (%d come)" % aiders.size())
	var hp0: float = v.hp
	for i in 300: sim2.tick(0.05)
	check(v.hp > hp0 + v.max_hp * 0.1, "and their wound is dressed")
	# a wildfire near the village: grown-ups fight it, children run from it
	var sim3 = _new_sim()
	var trees: Array = sim3.nodes.filter(func(n): return n.kind == "tree")
	trees.sort_custom(func(a, b): return a.pos.distance_to(D.VILLAGE) < b.pos.distance_to(D.VILLAGE))
	var t = trees[0]
	var kid = sim3.living().filter(func(o): return o.role == "child")[0]
	kid.pos = t.pos + Vector2(50, 20)
	sim3.nat.ignite(t)
	for i in 30: sim3.tick(0.05)
	check(sim3.units.any(func(o): return o.job.get("type", "") == "firefight"), "a fire near home brings people running to beat it out")
	check(kid.job.get("type", "") != "firefight" and kid.job.get("flee", false), "children run away from it")
	for i in 400:
		sim3.tick(0.05)
		if sim3.nat.burning.is_empty(): break
	check(sim3.nat.burning.is_empty() and sim3.nat.fire_size < 20, "the fire is beaten out before it spreads far (%d trees caught)" % sim3.nat.fire_size)

func test_config() -> void:
	print("\n== Events and reactions come from config ==")
	var Config = preload("res://scripts/config.gd")
	# every data file parses (a broken one is silently skipped in the game: notices.json once was)
	var broken: Array = []
	for dir in ["res://config"] + Array(DirAccess.get_directories_at("res://cultures")).map(func(d): return "res://cultures/" + d):
		for f in DirAccess.get_files_at(dir):
			if f.ends_with(".json") and not JSON.parse_string(FileAccess.get_file_as_string(dir + "/" + f)) is Dictionary: broken.append(dir + "/" + f)
	check(broken.is_empty(), "every config and culture file is valid JSON (%s)" % ", ".join(broken))
	var R = preload("res://scripts/reactions.gd")
	var ev: Dictionary = Config.load_cfg("events")
	var re: Dictionary = Config.load_cfg("reactions")
	check(not ev.is_empty() and not re.is_empty(), "config/events.json and config/reactions.json load")
	check(R.problems(re).is_empty(), "every reaction names a known response and who (%s)" % str(R.problems(re)))
	var sim = _new_sim()
	check(sim.hz.WEATHER.has("blizzard") and sim.hz.SEASON_DAYS == int(ev["seasons"]["days"]), "the weather and seasons are read from the config")
	# the numbers in the file are the ones the rules use
	var w = sim.spawn_predator(D.VILLAGE + Vector2(900, 0), D.VILLAGE)
	sim.hz.make_wolf(w)
	check(is_equal_approx(w.max_hp, float(ev["wolves"]["hp"])) and is_equal_approx(w.spd, float(ev["wolves"]["spd"])), "a wolf's strength comes from the config")
	# a user override merges over the game's file
	var base := {"a": {"x": 1, "y": 2}, "b": [1]}
	Config._merge(base, {"a": {"y": 5}, "c": true})
	check(base["a"]["x"] == 1 and base["a"]["y"] == 5 and base["c"] == true, "a user://config file overrides only the keys it has")
	# change the data, change the behaviour: with no earthquake reactions nobody takes cover
	sim.react.C = re.duplicate(true) # (configs are shared and read-only: this sim gets its own copy to change)
	sim.react.C["on"]["earthquake"] = []
	var u = sim.unit_by_name("Bai")
	sim.assign_gather(u, "wood")
	sim.nat.quake()
	check(u.job.get("type", "") == "gather", "an event with no reactions configured leaves people at their work")
	sim.react.C["on"]["earthquake"] = [{"do": "flee", "who": "all", "dist": 200}]
	sim.nat.quake()
	check(u.job.get("flee", false), "and a different reaction in the config is what they do")
	# a rival clan's grudges are data too
	var rv: Dictionary = sim.rivals.C
	var cid: String = sim.rivals.clans.keys()[0]
	var rel0: float = sim.rivals.clans[cid]["relation"]
	sim.rivals._deed(cid, "built_on_land")
	check(is_equal_approx(sim.rivals.clans[cid]["relation"], maxf(-100.0, rel0 + float(rv["deeds"]["built_on_land"]["relation"]))), "what our deeds do to a clan's feelings comes from config/rivals.json")

func test_gm_operations() -> void:
	print("\n== Reactions, weather and dilemmas as operations ==")
	var sim = _new_sim()
	for p in sim.predators: p.fled = true
	# freezing: the "freezing" reaction sends them to the fire, then back to work
	sim.hz.level = "normal"
	sim.hz.set_weather("blizzard")
	var u = sim.unit_by_name("Bai")
	sim.assign_gather(u, "wood")
	u.pos = D.VILLAGE + Vector2(700, 300)
	u.hp = u.max_hp * 0.4
	for k in 2: sim.tick(0.05) # (out of danger, a person is updated every other tick: level of detail)
	check(u.job.get("type", "") == "warm" and u.resume_job.get("type", "") == "gather", "someone freezing in a blizzard goes to the fire (and keeps their work)")
	sim.hz.set_weather("clear")
	u.hp = u.max_hp
	for i in 400:
		sim.tick(0.05)
		if u.job.get("type", "") == "gather": break
	check(u.job.get("type", "") == "gather", "warm again, they go back to work")
	# weather effects are data
	sim.hz.set_weather("rain")
	sim.hz.WEATHER = sim.hz.WEATHER.duplicate(true) # (its own copy to change)
	var rain: Dictionary = sim.hz.WEATHER["rain"]
	check(is_equal_approx(sim.hz.speed_mult(), float(rain["speed"])) and sim.hz.wet(), "rain slows walking by its configured amount, and is wet")
	rain["speed"] = 0.5
	check(is_equal_approx(sim.hz.speed_mult(), 0.5), "change the config and the rain changes")
	sim.hz.set_weather("clear")
	check(not sim.hz.set_weather("hailstorm"), "an unknown weather is refused")
	# a scout backs off from a beast, then scouts on
	var sim2 = _new_sim()
	var sc = sim2.unit_by_name("Tuo")
	sim2.assign_explore(sc)
	var tiger = sim2.predators.filter(func(p): return p.kind == "tiger")[0]
	tiger.fled = false
	tiger.fleeing = false
	tiger.pos = sc.pos + Vector2(150, 0)
	sim2.lod_on = false # (one tick: everyone updates in it, whatever their id)
	sim2.tick(0.05)
	sim2.lod_on = true
	check(sc.job.get("flee", false) and sc.resume_job.get("type", "") == "explore", "a scout who sees a beast backs away (beast_seen)")
	# panic: people hide in their huts until it passes
	var sim3 = _new_sim()
	var w = sim3.unit_by_name("Yan")
	sim3.assign_gather(w, "wood")
	sim3.story.run([{"panic": 8}], null)
	check(w.job.get("type", "") == "shelter", "a panic sends people to hide (reaction \"panic\")")
	for i in 120: sim3.tick(0.05)
	check(sim3.living().any(func(o): return o.act == "Hiding in a hut" and sim3.in_hut(o)), "they hide inside the huts")
	for i in 200: sim3.tick(0.05)
	check(w.job.get("type", "") == "gather" and not sim3.in_hut(w), "when the panic is over they come out and go back to work")
	# weather and reactions are actions too (scenarios, packs, a game master)
	sim3.hz.level = "normal"
	sim3.story.run([{"weather": "storm"}], null)
	check(sim3.hz.weather == "storm", "an action can bring a storm")
	sim3.story.run([{"react": "earthquake"}], null)
	check(sim3.living().any(func(o): return o.job.get("type", "") == "cover"), "and an action can set off a reaction")
	# posing a dilemma from outside: checked, then queued and run like any other
	var bad: Array = sim3.story.pose("x", {"title": "T", "text": "t", "options": [{"label": "a", "do": [{"spawn": "dragon"}]}, {"label": "b"}]})
	check(not bad.is_empty(), "a bad dilemma is refused with the reasons (%s)" % (bad[0] if bad else ""))
	var food0: float = sim3.stock["food"]
	var ok: Array = sim3.story.pose("gift", {"title": "A Gift", "text": "Strangers leave a basket at the fire.", "speaker": "best:lore",
		"options": [{"label": "Keep it", "do": [{"give": {"food": 10}}], "result": "%s shares out the food."}, {"label": "Leave it", "result": "The basket stays."}]})
	check(ok.is_empty() and "posed:gift" in sim3.story.pending, "a good one is queued (%s)" % str(ok))
	sim3.check_events()
	check(sim3.pending_event == "posed:gift" and sim3.event_def("posed:gift")["options"].size() == 2, "it comes up as a dilemma")
	var res: Dictionary = sim3.resolve_event("posed:gift", 0)
	check(sim3.stock["food"] >= food0 + 10 and res["text"].ends_with("shares out the food."), "and choosing runs its actions (%s)" % res["text"])

func test_dilemma_config() -> void:
	print("\n== The chieftain's dilemmas come from config ==")
	var Story = preload("res://scripts/story.gd")
	var sim = _new_sim()
	var dl: Dictionary = sim.DILEMMAS
	var bad: Array = []
	for id in dl:
		if id.begins_with("_"): continue
		for o in sim.story.options(dl[id]):
			for k in o:
				if not k in ["label", "desc", "cost", "cost_note", "needs", "chance", "when", "do", "result", "result_add", "else_do", "else_result"]: bad.append("%s: option key %s" % [id, k])
			for a in o.get("do", []) + o.get("else_do", []):
				for k in a:
					if not k in Story.ACTIONS: bad.append("%s: action %s" % [id, k])
	check(bad.is_empty(), "every dilemma uses known option keys and actions (%s)" % str(bad))
	# every one renders with its values filled in
	var cid: String = sim.rivals.clans.keys()[0]
	var other: String = sim.rivals.clans.keys()[-1]
	sim.rivals.clans[cid]["call_target"] = other
	sim.rivals.clans[cid]["demand"] = 20
	var ids := ["flood", "overpop", "chosen", "era2", "era3", "festival", "contact_" + cid, "demand_" + cid, "call_" + cid, "submit_" + cid]
	var leftover: Array = []
	for id in ids:
		var d: Dictionary = sim.event_def(id)
		var all: String = d.get("title", "") + d.get("text", "")
		for o in d.get("options", []): all += o["label"] + o["desc"]
		if d.get("options", []).is_empty() or all.contains("%s") or all.contains("%d"): leftover.append(id)
	check(leftover.is_empty(), "all of them render, with every value filled in (%s)" % str(leftover))
	var fl: Dictionary = sim.event_def("flood")
	check(fl["options"][1]["desc"].contains("%"), "the offering's chance is shown (%s)" % fl["options"][1]["desc"])
	# the festival's cost scales with the tribe
	sim.stock["food"] = 1000
	var food0: float = sim.stock["food"]
	sim.resolve_event("festival", 0)
	check(is_equal_approx(food0 - sim.stock["food"], sim.living().size() * 2) and sim.folk.festival_on(), "a great festival costs 2 food a head and starts the dancing")
	# a demand: pay, and the raid waits; refuse, and it comes
	var c: Dictionary = sim.rivals.clans[cid]
	c["met"] = true
	food0 = sim.stock["food"]
	sim.resolve_event("demand_" + cid, 0)
	check(is_equal_approx(food0 - sim.stock["food"], 20.0) and c["raid_t"] >= D.DAY_LEN * 3.9, "paying a demand hands over the food and puts off the raid")
	var war0: int = sim.predators.filter(func(p): return p.clan == cid and p.kind == "warrior").size()
	sim.resolve_event("demand_" + cid, 1)
	check(sim.predators.filter(func(p): return p.clan == cid and p.kind == "warrior").size() > war0, "refusing it brings their war band")
	# change the data, change the dilemma
	sim.DILEMMAS = sim.DILEMMAS.duplicate(true) # (its own copy to change)
	sim.DILEMMAS["overpop"]["options"][0]["label"] = "Found a colony"
	check(sim.event_def("overpop")["options"][0]["label"] == "Found a colony", "editing config/dilemmas.json changes the dilemma")

func test_layout() -> void:
	print("\n== The village is laid out in quarters (rules.json improvements.layout) ==")
	var sim = _new_sim()
	var imp = sim.improve
	var site: Vector2 = D.SITES[0]
	sim.add_structure("bonfire", site, true, "contract:1")
	var radius := float(D.STRUCTURES["palisade"]["r"])
	sim.walls.ring("palisade", site, radius, "contract:1", true, false)
	for home in ["longhouse", "hut"]:
		var p: Vector2 = imp.spot(home, "village", site, float(imp.C["outpost_reach"]))
		check(p.distance_to(site) + float(D.STRUCTURES[home]["r"]) < radius, "%s fits inside the outpost palisade" % home)
		if p != Vector2.INF: sim.add_structure(home, p, true, "contract:1")
	var lay: Dictionary = imp.C["layout"]
	sim.research("farming")
	sim.stock["wood"] = 4000.0
	while sim.living().size() < 60: sim.folk.add_family(6)
	var placed: Array = [] # [type, pos, how it was laid out]
	for k in 120:
		var want := ""
		var near := "village"
		if sim.built_of("farm_plot").size() < 4: want = "farm_plot"
		elif sim.built_of("totem_shrine").is_empty(): want = "totem_shrine"
		elif sim.built_of("granary").is_empty():
			want = "granary"
			near = "farm_plot"
		elif sim.pop_cap() < 150: want = "longhouse"
		else: break
		var how: String = imp.placing(want, D.VILLAGE)
		var p: Vector2 = imp.spot(want, near)
		if p == Vector2.INF: break
		sim.complete_structure(sim.add_structure(want, p), null)
		placed.append([want, p, how])
		sim.tier_t = 0.0
		sim.tick(0.05)
	check(sim.pop_cap() >= 150, "room was found for all of them (beds %d)" % sim.pop_cap())
	var wedge: float = imp.fields_dir(D.VILLAGE)
	var half := deg_to_rad(float(lay["fields"]["half_angle"]))
	var in_wedge := func(p: Vector2) -> bool: return absf(angle_difference(wedge, (p - D.VILLAGE).angle())) < half
	var fields := placed.filter(func(e): return e[0] == "farm_plot")
	check(fields.all(func(e): return in_wedge.call(e[1]) and e[1].distance_to(D.VILLAGE) >= float(lay["core"])), "fields lie in their wedge, beyond the plaza")
	var shrine = placed.filter(func(e): return e[0] == "totem_shrine")[0]
	check(shrine[2] == "ring" and shrine[1].distance_to(D.VILLAGE) <= float(lay["ring"]["last"]) + 1.0, "the shrine stands on the ring round the plaza (%s)" % str(shrine[1] - D.VILLAGE))
	var halls := placed.filter(func(e): return e[0] == "longhouse")
	check(halls.any(func(e): return e[2] == "grid"), "a village lays out its homes on the grid")
	var L: Dictionary = lay["lattices"]["homes"]
	var coords := {}
	for k in range(-12, 13):
		if k != 0: coords[roundi(imp.lot_coord(k, L))] = true
	var on_grid := func(p: Vector2) -> bool: return coords.has(roundi(p.x - D.VILLAGE.x)) and coords.has(roundi(p.y - D.VILLAGE.y))
	check(halls.filter(func(e): return e[2] == "grid").all(func(e): return on_grid.call(e[1]) and not in_wedge.call(e[1])), "its homes stand on lots, in rows, outside the fields")
	check(not halls.any(func(e): return absf(e[1].x - D.VILLAGE.x) < float(L["street"]) / 2.0 + 30.0 or absf(e[1].y - D.VILLAGE.y) < float(L["street"]) / 2.0 + 30.0), "the main streets through the plaza stay open")
	var clash := false
	for i in placed.size():
		for j in range(i + 1, placed.size()):
			if placed[i][1].distance_to(placed[j][1]) < D.STRUCTURES[placed[i][0]]["r"] + D.STRUCTURES[placed[j][0]]["r"]: clash = true
	check(not clash, "no two buildings overlap")
	var yard := float(sim.soc.LOOKS["yard"]["dist"]) + 4.0 # (a home's yard props stand this far beyond its radius)
	var cramped := 0
	for i in halls.size():
		for j in range(i + 1, halls.size()):
			if halls[i][1].distance_to(halls[j][1]) < 2.0 * (float(D.STRUCTURES["longhouse"]["r"]) + yard): cramped += 1
	check(cramped == 0, "homes stand with room between them, their yards apart (%d too close)" % cramped)
	check(imp.summary()["layout"]["homes"] == "grid" and imp.plans.size() >= 1, "a game master can read the layout (%s)" % str(imp.summary()["layout"]))

func test_campfire_retires() -> void:
	print("\n== The campfire grows into the council fire; the extra fires go out ==")
	var sim = _new_sim()
	var imp = sim.improve
	sim.time = D.DAY_LEN * 0.3 # (by day)
	sim.stock["wood"] = 500.0
	sim.stock["stone"] = 100.0
	var centre = sim.nearest_serving("warmth", D.VILLAGE)
	var extra = sim.add_structure("bonfire", D.VILLAGE + Vector2(330, -260), true)
	var lone = sim.add_structure("bonfire", D.VILLAGE + Vector2(-300, 330), true)
	check(not sim.obsolete("bonfire") and not imp.retire_one(), "a campfire is not outdated before there is a council fire")
	check(imp.retire(extra.id) != "", "nor can it be retired")
	while sim.living().size() < 60: sim.folk.add_family(6) # (past the face-to-face size, disputes need keeping: order's price buys the council fire)
	sim.techs["code"] = true
	sim.techs["fire"] = true # (a hearth warms twice as far)
	var up := {}
	for r in imp.wanted():
		if r.get("upgrade", "") == "bonfire": up = r
	check(not up.is_empty() and imp._upgrade_target(up) == centre, "with Tribal Code and a village past face-to-face size, the first fire is the one to become a council ring")
	check(sim.upgrade(centre.id, "council_ring") == "", "the upgrade starts")
	centre.reno = false
	centre.type = "council_ring"
	sim.buildings_changed()
	check(sim.obsolete("bonfire") and "bonfire" in imp.summary()["outdated"], "now campfires are outdated (structures.json obsolete)")
	check(sim.nearest_serving("gather", D.VILLAGE + Vector2(20, 0)) == centre and sim.nearest_serving("haven", D.VILLAGE) == centre, "the council fire gathers and shelters the village")
	check(not imp.wanted().any(func(r): return r["structure"] == "bonfire" and str(r.get("at", "village")) == "village"), "the planner lays out no more campfires at the village")
	check(not imp.covered(extra), "a fire with no other warmth near it is not put out")
	var lh = sim.add_structure("longhouse", extra.pos + Vector2(80, 0), true)
	sim.buildings_changed()
	check(imp.covered(extra) and not imp.covered(lone), "a longhouse hearth beside it covers its warmth")
	var n0: int = sim.built_of("bonfire").size()
	check(imp.retire_one() and sim.struct_by_id(extra.id) == null and sim.struct_by_id(lone.id) != null and sim.built_of("bonfire").size() == n0 - 1, "the planner puts out the covered fire, and only that one")
	check(not imp.retire_one(), "one at a time, and none left to put out")
	check(sim.struct_by_id(lh.id) != null and sim.struct_by_id(centre.id) != null, "the council fire and the longhouse stand")

func test_improvements() -> void:
	print("\n== The village lays out improvements ==")
	var sim = _new_sim()
	var imp = sim.improve
	sim.time = D.DAY_LEN * 0.3 # (by day)
	sim.stock["wood"] = 200
	sim.techs["pottery"] = true
	sim.stock["food"] = sim.food_cap()
	imp.update(100.0)
	check(imp.open_sites() == 0, "without a Steward nobody plans (planner steward)")
	var game_cfg: Dictionary = preload("res://scripts/config.gd").load_cfg("rules")["improvements"]
	check(str(game_cfg["planner"]) == "anyone" and float(game_cfg.get("anyone_every_mult", 1.0)) > 1.0, "in the game, without a Steward the tribe's best at lore plans, more slowly")
	var st = sim.living().filter(func(u): return u.role == "")[0]
	sim.appoint(st, "steward")
	var wants: Array = imp.wanted()
	var prices: Array = wants.map(func(r): return sim.soc.build_price(r))
	check(wants.size() >= 1 and float(prices[0]) == prices.max(), "the first want is the one priced highest (%s)" % str(wants.map(func(r): return r["structure"])))
	var first_t: String = wants[0]["structure"]
	var n0: int = sim.structures.size()
	var wood0: float = sim.stock["wood"]
	imp.update(100.0) # no advisor connected: builds the first want at once
	var g = sim.structures.back()
	check(sim.structures.size() == n0 + 1 and g.type == first_t and not g.built and g.paid, "the Steward lays out a paid site of it (%s)" % first_t)
	check(is_equal_approx(wood0 - sim.stock["wood"], D.STRUCTURES[first_t]["wood"]), "its wood comes from the stockpile")
	check(D.region_at(g.pos) == D.region_at(D.VILLAGE) and not D.is_water(g.pos) and g.pos.distance_to(D.VILLAGE) < 450, "on dry land by the village (%s)" % str(g.pos))
	var clash: bool = sim.structures.any(func(s): return s != g and not D.STRUCTURES[s.type].get("ring", false) and s.pos.distance_to(g.pos) < D.STRUCTURES[s.type]["r"] + D.STRUCTURES["granary"]["r"])
	check(not clash, "not on top of another building")
	imp.update(100.0)
	check(sim.structures.size() == n0 + 1, "one site at a time (max_sites 1)")
	# finish it; granaries until the stores hold a winter's eating: then none is wanted
	g.built = true
	g.progress = g.work
	var gr: Dictionary = imp.C["list"].filter(func(r): return r.get("structure", "") == "granary")[0]
	for k in 6:
		if sim.soc.build_price(gr) <= 0.0: break
		var more = sim.add_structure("granary", sim.dry_spot(D.VILLAGE + Vector2(-200 + 70 * k, 220)))
		sim.complete_structure(more, null)
	sim.stock["food"] = 10
	imp.update(100.0)
	check(sim.soc.build_price(gr) <= 0.0 and not sim.structures.any(func(s): return s.type == "granary" and not s.built), "no new Granary once the stores hold a winter's eating")
	for s in sim.structures: s.built = true # (whatever else was laid out meanwhile)
	# several wants: the advisor is asked, and only its options can be chosen
	sim.stock["food"] = sim.food_cap()
	sim.stock["wood"] = 200
	sim.techs["farming"] = true
	while sim.living().size() < sim.pop_cap() + 4: sim.folk.add_family(4) # (more people than beds: homes and fields are both priced)
	var asked := []
	sim.advice_wanted.connect(func(ctx): asked.append(ctx))
	var opts: Array = imp.wanted().map(func(r): return r["structure"])
	imp.update(100.0)
	if opts.size() > 1:
		check(asked.size() == 1 and asked[0]["options"].size() == opts.size() and not asked[0]["leader"].is_empty(), "with several wants the Steward's node is asked (%s)" % str(opts))
		var n1: int = sim.structures.size()
		imp.choose("smelter", "Bronze!") # not an option: the first one is built
		check(sim.structures.size() == n1 + 1 and sim.structures.back().type == opts[0], "an answer outside the options falls back to the first want")
	else:
		check(false, "expected several wants, got %s" % str(opts))
	# a game master's order and the summary
	sim.structures.back().built = true
	var why: String = imp.order("hut")
	check(why == "", "a game master can order an improvement (no conditions) %s" % why)
	check(imp.order("castle") == "Unknown structure", "unknown structures are refused")
	var sm: Dictionary = imp.summary()
	check(sm["on"] and sm["planner"] == st.name and sm.has("wanted"), "the planner's state is readable (%s)" % str(sm))
	check("granary" in D.CONTRACT_STRUCTURES, "settlement contracts may build a Granary")

func test_audio() -> void:
	print("\n== Sound and music (config/audio.json, synth.gd) ==")
	var C: Dictionary = preload("res://scripts/config.gd").load_cfg("audio")
	var sounds: Dictionary = C["sounds"]
	var silent: Array = []
	for id in ["chop", "flute", "wind", "drum_low"]:
		var w: AudioStreamWAV = preload("res://scripts/synth.gd").render(sounds[id])
		var pk := 0
		for i in range(0, w.data.size(), 2): pk = maxi(pk, absi(w.data.decode_s16(i)))
		if pk < 1000 or w.get_length() <= 0.0: silent.append(id)
	check(silent.is_empty(), "recipes render to audible sounds (%s)" % str(silent))
	var w2: AudioStreamWAV = preload("res://scripts/synth.gd").render(sounds["wind"])
	check(w2.loop_mode == AudioStreamWAV.LOOP_FORWARD, "loops loop")
	# every sound the rules name exists
	var used: Array = []
	for k in ["on_log", "on_alert", "on_signal", "on_happening"]: used += C[k].values()
	used.append(C["ui_click"])
	for j in C["jobs"]["list"]: used.append(j["sound"])
	used.append(C["jobs"]["beasts"]["sound"])
	for a in C["ambience"] + C["random"]: used.append(a["sound"])
	for m in C["music"]["moods"]: used += m["drums"].keys()
	used += ["flute", "drone"]
	var missing: Array = used.filter(func(id): return not sounds.has(id))
	check(missing.is_empty(), "every sound named in the rules has a recipe (%s)" % str(missing))
	var sim = _new_sim()
	var bad: Array = C["on_signal"].keys().filter(func(sg): return not sim.has_signal(sg))
	check(bad.is_empty(), "on_signal names real sim signals (%s)" % str(bad))
	var cues := []
	sim.sound_cue.connect(func(id, at): cues.append([id, at]))
	sim.story.run([{"sound": "horn", "at": "village"}], null)
	check(cues.size() == 1 and cues[0][0] == "horn" and cues[0][1] == D.VILLAGE, "the story action \"sound\" cues a sound at a place")
	var heard := []
	sim.happened.connect(func(id): heard.append(id))
	sim.cult.on_event("lightning")
	check(heard == ["lightning"], "nature's happenings reach the sound (sim.happened)")

func test_save_load() -> void:
	print("\n== Save and load ==")
	var SG = preload("res://scripts/save_game.gd")
	var a = _new_sim()
	a.appoint(a.living()[0], "steward")
	var u = a.unit_by_name("Panshi")
	var r := Persona.propose(a.contracts.negotiation_ctx(u, "Found a new settlement on the frontier", {}, false))
	a.contracts.create(a.contracts.sanitize(r["blueprint"], {}, u)["blueprint"], u, "Found a new settlement on the frontier")
	for i in 600: a.tick(0.05)
	var settings := {"map": "the_ford", "tribes": 0, "seed": 1, "culture": ""}
	check(SG.write("test_slot", a, settings, {"cam": Vector2(1, 2)}) == "", "the game is written to a slot")
	var data: Dictionary = SG.read("test_slot")
	check(not data.is_empty() and data["settings"]["map"] == "the_ford" and data["extra"]["cam"] == Vector2(1, 2), "and read back with its settings")
	check(SG.slots().any(func(h): return h["slot"] == "test_slot" and h["day"] == a.day()), "the save list shows it (day %d)" % a.day())
	var b = _new_sim()
	SG.decode_into(b, data["sim"])
	check(is_equal_approx(b.time, a.time) and b.units.size() == a.units.size() and b.structures.size() == a.structures.size() and b.nodes.size() == a.nodes.size(), "time, people, buildings and nature come back")
	var same := true
	for i in a.units.size():
		if a.units[i].pos != b.units[i].pos or a.units[i].name != b.units[i].name or a.units[i].job != b.units[i].job: same = false
	check(same, "everyone is where they were, doing what they did")
	check(b.stock == a.stock and b.techs == a.techs and b.vice == a.vice and b.explored == a.explored, "stocks, wisdom, roles and the explored land")
	check(b.evo.sim == b and b.improve.sim == b and b.contracts.list.size() == a.contracts.list.size(), "the sub-systems point at the loaded game")
	check(b.unit_by_id(a.living()[0].id).title == "Steward", "the Steward is still the Steward")
	# the same future: both games run on from the same random seed
	seed(99)
	for i in 400: a.tick(0.05)
	seed(99)
	for i in 400: b.tick(0.05)
	var drift: Array = []
	for i in mini(a.units.size(), b.units.size()):
		if a.units[i].pos.distance_to(b.units[i].pos) > 0.01: drift.append(a.units[i].name)
	check(drift.is_empty() and a.units.size() == b.units.size() and is_equal_approx(a.stock["food"], b.stock["food"]), "a loaded game plays on exactly as the saved one would (%s)" % str(drift))
	check(SG.read("../evil") .is_empty() and SG.write("a/b", a, settings) != "", "slot names can't leave the saves folder")
	var legacy_slot := "test_legacy_%d" % OS.get_process_id()
	var legacy_path: String = SG.path_of(legacy_slot)
	var legacy := FileAccess.open_compressed(legacy_path, FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
	legacy.store_var(data)
	legacy.close()
	check(SG.read(legacy_slot).get("settings") == settings, "a single-record legacy save loads")
	var listed := func(): return SG.slots().any(func(h): return h.slot == legacy_slot and h.day == data.head.day)
	check(listed.call() and listed.call(), "a legacy header is recovered and still lists from its sidecar")
	var sidecar := legacy_path.get_basename() + ".json"
	check(FileAccess.file_exists(sidecar), "the recovered legacy header is cached")
	check(SG.write(legacy_slot, a, settings) == "" and not FileAccess.file_exists(sidecar), "overwriting a legacy slot retires its sidecar")
	for key in ["settings", "sim"]:
		var broken := data.duplicate()
		broken[key] = {}
		legacy = FileAccess.open_compressed(legacy_path, FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
		legacy.store_var(data.head)
		legacy.store_var(broken)
		legacy.close()
		check(SG.read(legacy_slot).is_empty(), "reject invalid saved " + key)
	# A damaged file is nothing, never an error: junk where a save should be reads as {} and is
	# not listed, and a save shaped like this one but holding people this build doesn't know
	# drops them, not nulls. (Truncated files are the writes' own doing to prevent -- atomic tmp
	# and rename -- and half a zstd frame is the variant decoder's to log about.)
	for junk in ["empty", "bytes", "string", "dict"]:
		var jf: FileAccess = null
		if junk == "empty": jf = FileAccess.open(SG.path_of("test_fuzz"), FileAccess.WRITE)
		else:
			jf = FileAccess.open_compressed(SG.path_of("test_fuzz"), FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD)
			match junk:
				"bytes": jf.close(); jf = FileAccess.open(SG.path_of("test_fuzz"), FileAccess.WRITE); jf.store_buffer("this is definitely not a save".to_ascii_buffer())
				"string": jf.store_var("not a save")
				"dict": jf.store_var({"hello": 1})
		jf.close()
		check(SG.read("test_fuzz").is_empty(), "a %s file where a save should be reads as nothing" % junk)
		check(not SG.slots().any(func(h): return h.slot == "test_fuzz"), "and it is not listed")
	SG.remove("test_fuzz")
	var shaped: Dictionary = data["sim"].duplicate(true)
	var persons: Array = shaped["units"]
	check(not persons.is_empty() and persons[0] is Dictionary, "the save describes its people")
	var held := {} # the ids this world's rules point at (ghosting an office-holder would rightly leave it dangling)
	for k in shaped:
		if k.ends_with("_id") and shaped[k] is int: held[shaped[k]] = true
	for k in shaped.get("vice", {}): held[shaped["vice"][k]] = true
	var idx := -1
	for i in persons.size():
		if not held.has(persons[i]["id"]):
			idx = i
			break
	check(idx >= 0, "the save has a person holding no office")
	(persons[idx] as Dictionary)["__cls"] = "Ghost"
	persons.append({"__ref": 98765})
	var c = _new_sim()
	SG.decode_into(c, shaped)
	check(not c.units.any(func(x): return x == null), "people a save describes but this build doesn't know are dropped, not null")
	var broken: Array = c.check_invariants()
	check(c.living().size() > 0 and broken.is_empty(), "the loaded world stands up (broken: %s)" % [str(broken)])
	for i in 40: c.tick(0.05)
	check(true, "and it plays on")
	SG.remove(legacy_slot)
	SG.remove("test_slot")
	check(SG.read("test_slot").is_empty(), "a save can be removed")

func test_renovate_settlements() -> void:
	print("\n== Renovating the settlements too ==")
	var sim = _new_sim()
	for p in sim.predators: p.fled = true
	var site: Vector2 = sim.contracts.next_site()
	var c := E.Contract.new()
	c.id = sim.uid(); c.kind = "settle"; c.status = "done"; c.site = site
	sim.contracts.list.append(c)
	var huts: Array = []
	for i in 2: huts.append(sim.add_structure("hut", site + Vector2(60 * i - 30, 40), true, "contract:%d" % c.id))
	var settlers: Array = sim.living().slice(0, 2)
	for u in settlers:
		u.home = site
		u.pos = site + Vector2(10, 0)
		sim.set_job(u, {})
	sim.techs["fire"] = true
	sim.techs["pottery"] = true
	sim.evo.era = 2
	var old: Array = sim.outdated()
	check(huts.all(func(h): return h in old), "a settlement's old huts are outdated too (%d in all)" % old.size())
	sim.stock["wood"] = 300
	check(sim.renovate([]) == "", "renovation starts")
	check(settlers.any(func(u): return u.job.get("type", "") == "build" and huts.any(func(h): return h.id == u.job.get("struct_id", -1))), "the settlers rebuild their own huts")
	check(not sim.living().any(func(u): return u.home.distance_to(D.VILLAGE) < 60 and huts.any(func(h): return h.id == u.job.get("struct_id", -1))), "the village's people stay home")
	_run(sim, 120)
	check(huts.all(func(h): return h.style == 2 and not h.reno), "the settlement's huts are rebuilt in mud & thatch")
	check(sim.structures.filter(func(s): return s.owner == "village" and s.type == "hut" and s.style == 2).size() >= 2, "and the village's too")

func test_building_panel() -> void:
	print("\n== One building at a time: renovate, upgrade, demolish ==")
	var sim = _new_sim()
	for p in sim.predators: p.fled = true
	var hut = sim.structures.filter(func(s): return s.type == "hut" and s.built)[0]
	sim.stock["wood"] = 100
	var ups: Array = sim.upgrades_for(hut)
	check(ups.size() == 1 and ups[0]["to"] == "large_hut" and ups[0]["why"] == "", "a Hut can become a Large Hut (%s)" % str(ups))
	var diff: int = ups[0]["wood"]
	check(diff == D.STRUCTURES["large_hut"]["wood"] - D.STRUCTURES["hut"]["wood"], "for the difference in wood (%d)" % diff)
	var shrine = sim.add_structure("totem_shrine", D.VILLAGE + Vector2(-150, 120), true)
	check(sim.upgrades_for(shrine)[0]["why"] != "", "a Grand Altar needs its wisdom first")
	check(sim.upgrade(hut.id, "palisade") != "", "only the upgrade paths in config")
	var w0: float = sim.stock["wood"]
	check(sim.upgrade(hut.id, "large_hut") == "" and is_equal_approx(w0 - sim.stock["wood"], diff), "the upgrade starts and is paid")
	check(hut.reno and hut.upgrade == "large_hut" and hut.built, "the hut stays a home while it is rebuilt")
	check(sim.living().any(func(u): return u.job.get("struct_id", -1) == hut.id), "someone goes to do the work")
	check(sim.upgrades_for(hut)[0]["why"] != "", "no second upgrade while one is going")
	var data: Dictionary = preload("res://scripts/save_game.gd").encode(sim)
	var sim2 = _new_sim()
	preload("res://scripts/save_game.gd").decode_into(sim2, data)
	check(sim2.struct_by_id(hut.id).upgrade == "large_hut", "an upgrade under way is saved")
	_run(sim, 90)
	check(hut.type == "large_hut" and not hut.reno and hut.upgrade == "" and hut.work == D.STRUCTURES["large_hut"]["work"], "it becomes a Large Hut")
	# renovate one
	sim.techs["fire"] = true
	sim.techs["pottery"] = true
	sim.evo.era = 2
	var other = sim.structures.filter(func(s): return s.type == "hut" and s.built and s.style == 1)[0]
	var n_old: int = sim.outdated().size()
	check(sim.renovate_one(other.id) == "" and other.reno and sim.outdated().size() == n_old - 1, "one old hut can be renovated on its own")
	# demolish
	var bonfire = sim.add_structure("bonfire", D.VILLAGE + Vector2(200, 200), true)
	w0 = sim.stock["wood"]
	check(sim.demolish(bonfire.id) == "" and sim.struct_by_id(bonfire.id) == null, "a building can be pulled down")
	check(is_equal_approx(sim.stock["wood"] - w0, floorf(D.STRUCTURES["bonfire"]["wood"] * 0.5)), "giving back half its wood")
	var site = sim.place_structure("hut", D.VILLAGE + Vector2(260, -200))
	w0 = sim.stock["wood"]
	sim.demolish(site.id)
	check(is_equal_approx(sim.stock["wood"] - w0, D.STRUCTURES["hut"]["wood"]), "a cancelled building site gives all its wood back")
	var sleeper = sim.living()[0]
	sleeper.bed_id = other.id
	sim.demolish(other.id)
	check(sleeper.bed_id == -1, "whoever slept there needs a new bed")
	var bg = sim.add_structure("burial_ground", D.VILLAGE + Vector2(-300, -300), true)
	check(sim.demolish(bg.id) != "" and sim.struct_by_id(bg.id) != null, "the burial ground is never pulled down")
	# the Steward upgrades a hut when beds run short
	var s3 = _new_sim()
	s3.time = D.DAY_LEN * 0.3
	s3.stock["wood"] = 200
	s3.appoint(s3.living()[0], "steward")
	var kid := 0
	while s3.living().size() <= s3.pop_cap():
		kid += 1
		s3.units.append(s3.folk.make_child("Kid%d" % kid, null))
	var wants: Array = s3.improve.wanted().map(func(r): return r["structure"])
	check("large_hut" in wants, "with people sleeping out, a bigger hut is wanted (%s; %d people, %d beds)" % [str(wants), s3.living().size(), s3.pop_cap()])
	s3.improve.choose("", "") # (nothing asked: no-op)
	s3.improve.update(100.0)
	check(s3.structures.any(func(s): return (s.type == wants[0] and not s.built) or s.upgrade == wants[0]), "and the Steward lays out the want priced highest first (%s of %s)" % [wants[0], str(wants)])

func test_walls() -> void:
	print("\n== Walls of any shape, that block everyone but at their gates ==")
	var sim = _new_sim()
	for p in sim.predators: p.fled = true
	sim.stock["wood"] = 2000
	sim.stock["stone"] = 2000
	var W = sim.walls
	var C: Dictionary = W.C
	var base: Dictionary = D.STRUCTURES["palisade"]
	# a square of land far from the village, on its side of the water
	var c := Vector2.INF
	for k in range(14, 4, -1):
		for a in 16:
			var q: Vector2 = D.VILLAGE + Vector2.from_angle(a * TAU / 16) * 150.0 * k
			var ok := q.x > 400 and q.y > 400 and q.x < D.W - 400 and q.y < D.H - 400 and D.same_side(q, D.VILLAGE) and q.distance_to(D.VILLAGE) > 900
			for i in 24: if ok and (D.is_water(q + Vector2.from_angle(i * TAU / 24) * 260.0) or D.river_dist(q + Vector2.from_angle(i * TAU / 24) * 260.0) < 60): ok = false
			if ok and not sim.structures.any(func(s): return s.pos.distance_to(q) < 400):
				c = q
				break
		if c != Vector2.INF: break
	check(c != Vector2.INF, "found open land for a walled square")
	var growing = _new_sim()
	var settlement := E.Contract.new()
	settlement.kind = "settle"
	settlement.status = "done"
	settlement.site = c
	growing.contracts.list.append(settlement)
	var enclosure: Array = growing.walls.ring("palisade", c, 100.0, "contract:1", true)
	var first_gate = enclosure.filter(func(s): return s.gate)[0]
	var home = growing.add_structure("hut", c + c.direction_to(first_gate.pos) * 225.0, true)
	growing.stock.wood = 0
	check(growing.walls.extend_settlement(c).is_empty(), "an extension waits for timber")
	growing.stock.wood = 2000
	var extension: Array = growing.walls.extend_settlement(c)
	check(not extension.is_empty() and growing.stock.wood < 2000 and extension.any(func(s): return s.gate), "outlying home gets paid wall sites and a new gate")
	check(growing.walls.inside_def(c) > 0 and growing.walls.extend_settlement(c).is_empty(), "original ring stands while its extension is under construction")
	for s in extension: growing.complete_structure(s, null)
	check(growing.walls.inside_def(home.pos) > 0 and growing.walls.extend_settlement(c).is_empty(), "finished extension protects the home without another order")
	growing.dispose()
	var u = sim.living().filter(func(o): return o.role == "")[0]
	# round the end of a wall that doesn't close
	var bar: Array = W.place_line("palisade", c + Vector2(-120, 0), c + Vector2(120, 0))
	for s in bar: sim.complete_structure(s, null)
	u.pos = c + Vector2(0, -60)
	var cross_bar := false
	u.path = [c + Vector2(0, 60)]
	for i in 400:
		sim.time += 0.05
		var before: Vector2 = u.pos
		if sim.step_move(u, 0.05, 60.0): break
		if absf(u.pos.x - c.x) < 120 and signf(u.pos.y - c.y) != signf(before.y - c.y) and before.y != c.y: cross_bar = true
	check(not bar.is_empty() and u.pos.distance_to(c + Vector2(0, 60)) < 2.0 and not cross_bar, "a wall that doesn't close is walked round (%d pieces, %s from the goal)" % [bar.size(), u.pos.distance_to(c + Vector2(0, 60))])
	for s in bar: sim.structures.erase(s)
	sim.buildings_changed()
	var h := 150.0
	var corners: Array = [c + Vector2(-h, -h), c + Vector2(h, -h), c + Vector2(h, h), c + Vector2(-h, h)]
	var mine := func() -> Array: return W.pieces().filter(func(s): return s.pos.distance_to(c) < h * 1.6) # (the square's: the clans' villages have walls of their own)
	# laying out: a line costs by its length, cut into pieces
	var w0: float = sim.stock["wood"]
	var line: Array = W.place_line("palisade", corners[0], corners[1])
	var L := 2.0 * h
	check(not line.is_empty() and line.all(func(s): return s.size <= float(C["piece"]) + 0.01 and not s.built and s.paid), "a line is laid out as paid sites, no piece longer than walls.piece (%d pieces)" % line.size())
	check(is_equal_approx(w0 - sim.stock["wood"], ceilf(float(base["wood"]) * L / float(C["cost_len"]))), "its wood is by its length (%d)" % (w0 - sim.stock["wood"]))
	check(W.line_block("palisade", c, c + Vector2(5, 0)) == "Too short", "a line too short is refused")
	var hut = sim.add_structure("hut", c + Vector2(0, 400), true)
	check(W.line_block("palisade", c + Vector2(-100, 400), c + Vector2(100, 400)) == "Through a building", "nor through a building")
	sim.structures.erase(hut)
	sim.buildings_changed()
	check(W.snap(corners[1] + Vector2(10, 6)) == corners[1], "a line's end snaps to a wall's end near it")
	W.place_line("palisade", W.snap(corners[1] + Vector2(5, 5)), corners[2])
	W.place_line("palisade", corners[2], corners[3])
	var last: Array = W.place_line("palisade", corners[3], W.snap(corners[0] + Vector2(-4, 8)))
	check(not last.is_empty() and last[last.size() - 1].b == corners[0], "four lines close the square")
	check(not sim.inside_wall(c), "a wall still being built shuts nobody in")
	for s in mine.call(): sim.complete_structure(s, null)
	check(mine.call().size() >= 4 and mine.call().all(func(s): return s.built and s.hp == float(base["hp"])), "finished pieces stand at the type's strength")
	check(sim.inside_wall(c) and not sim.inside_wall(c + Vector2(h + 60, 0)), "inside the square is inside the wall, outside is not")
	u.pos = c
	var d_in: float = sim.unit_def(u)
	u.pos = c + Vector2(h + 60, 0)
	check(sim.unit_def(u) < d_in, "and inside, people fight better (+%d)" % roundi(d_in - sim.unit_def(u)))
	# nobody crosses: shut in, one of ours walks to the wall and gives up
	var walk := func(e, to: Vector2, secs: float) -> bool: # (true if it never crossed the square's edge)
		e.path = [to]
		var was: bool = absf(e.pos.x - c.x) < h and absf(e.pos.y - c.y) < h
		var kept := true
		for i in int(secs / 0.05):
			sim.time += 0.05
			if sim.step_move(e, 0.05, 60.0): break
			var now: bool = absf(e.pos.x - c.x) < h and absf(e.pos.y - c.y) < h
			if now != was: kept = false
		return kept
	u.pos = c
	sim.set_job(u, {"type": "gather", "res": "wood"})
	var out_there: Vector2 = c + Vector2(h + 200, 0)
	check(walk.call(u, out_there, float(C["give_up"]) + 8.0), "shut in with no gate, nobody crosses the wall")
	check(u.pos.distance_to(out_there) > h and u.job.is_empty(), "they give up the errand at the wall")
	# a gate opens for us, and not for a wolf
	var east: Array = mine.call().filter(func(s): return s.a.x > c.x + h - 1 and s.b.x > c.x + h - 1)
	var g = east[east.size() / 2]
	var gerr: String = W.make_gate(g.id)
	check(gerr == "" and g.gate, "a piece of it is made a gate (%s, %d east pieces)" % [gerr, east.size()])
	u.pos = c
	u.siege_id = -1
	walk.call(u, out_there, 30.0)
	check(u.pos.distance_to(out_there) < 2.0, "our people walk out through the gate")
	var wolf = sim.spawn_predator(c + Vector2(h + 100, 30), null)
	wolf.kind = "wolf"
	check(walk.call(wolf, c, float(C["give_up"]) + 8.0) and absf(wolf.pos.x - c.x) > h, "a wolf finds the gate shut")
	check(wolf.fleeing, "and gives up")
	# a war band hacks its way in; the breach is mended
	var raider = sim.spawn_predator(c + Vector2(-h - 60, 0), null)
	raider.kind = "warrior"
	raider.clan = "ochre"
	raider.atk = 40.0
	walk.call(raider, c, 60.0)
	var gap: Array = mine.call().filter(func(s): return s.breached)
	check(gap.size() >= 1 and raider.pos.distance_to(c) < 2.0, "a war band breaks through and gets in (%d down)" % gap.size())
	check(not sim.inside_wall(c), "a breach opens the wall")
	W.repairs(100.0)
	check(gap.all(func(s): return s.paid), "the breach is paid for again from the stores")
	for s in gap: sim.complete_structure(s, null)
	check(sim.inside_wall(c) and gap.all(func(s): return not s.breached and s.hp > 0.0), "and rebuilt, it closes the wall again")
	# saved; an old save's ring becomes pieces
	var data: Dictionary = preload("res://scripts/save_game.gd").encode(sim)
	var s2 = _new_sim()
	preload("res://scripts/save_game.gd").decode_into(s2, data)
	var g2 = s2.struct_by_id(g.id)
	check(g2 != null and g2.gate and g2.a == g.a and g2.b == g.b, "the pieces, their ends and gates are saved")
	var old = s2.add_structure("palisade", D.VILLAGE + Vector2(1000, 0), true)
	old.size = 120.0
	check(s2.walls.migrate() == 1 and s2.struct_by_id(old.id) == null and s2.walls.pieces().filter(func(s): return s.pos.distance_to(D.VILLAGE + Vector2(1000, 0)) < 130).size() >= 8, "an old ring wall becomes a ring of pieces")
	check(sim.check_invariants().is_empty(), "nothing is broken (%s)" % str(sim.check_invariants()))

func test_structures_config() -> void:
	print("\n== Buildings are data (config/structures.json) ==")
	var cfg: Dictionary = preload("res://scripts/config.gd").load_cfg("structures")
	var bad: Array = []
	for k in cfg["build_menu"] + cfg["contract_builds"] + cfg["aliases"].values():
		if not D.STRUCTURES.has(k): bad.append(k)
	check(bad.is_empty(), "the build menu, contract builds and aliases name only real buildings %s" % [bad])
	var hz_bad: Array = []
	for k in D.STRUCTURES:
		for h in D.STRUCTURES[k].get("hazards", []):
			if not h in ["lightning", "wildfire", "flood", "quake"]: hz_bad.append("%s:%s" % [k, h])
		for v in D.STRUCTURES[k].get("drift", {}):
			if not D.CULTURE_AXES.has(v): hz_bad.append("%s drift %s" % [k, v])
	check(hz_bad.is_empty(), "every hazard and culture drift a building names exists %s" % [hz_bad])
	var sim = _new_sim()
	var hut = sim.add_structure("hut", D.VILLAGE + Vector2(300, 0), true)
	var wall = sim.walls.ring("palisade", D.VILLAGE, 200.0, "village", true)[0]
	var fire = sim.add_structure("bonfire", D.VILLAGE + Vector2(0, 300), true)
	check(sim.hit_by(hut, "lightning") and sim.hit_by(hut, "quake") and sim.hit_by(hut, "flood") and sim.hit_by(hut, "wildfire"), "a hut can be struck, shaken, flooded and burned")
	check(sim.hit_by(wall, "wildfire") and not sim.hit_by(wall, "flood") and not sim.hit_by(wall, "quake") and not sim.hit_by(wall, "lightning"), "a palisade only burns: floods and quakes don't bring it down")
	check(not sim.hit_by(fire, "wildfire") and sim.hit_by(fire, "flood"), "a bonfire doesn't burn down, but a flood puts it out")
	check(sim.wall_def(D.VILLAGE + Vector2(50, 0)) == float(D.STRUCTURES["palisade"]["inside_def"]) and sim.wall_def(D.VILLAGE + Vector2(2000, 0)) == 0.0, "a wall's DEF comes from its config, only inside it")
	check("hut" in D.STYLED and not "bonfire" in D.STYLED, "the era styles follow the styled flag")
	check(sim.xp_need(0) == float(sim.RULES["skills"]["xp_base"]) and sim.MAX_LV == int(sim.RULES["skills"]["max_lv"]), "XP and the level cap come from rules.json skills")

func test_ranks() -> void:
	print("\n== Ranks earned by deeds (config/ranks.json) ==")
	var sim = _new_sim()
	var R = sim.ranks
	var cfg: Dictionary = preload("res://scripts/config.gd").load_cfg("ranks")
	var bad: Array = []
	for k in D.SKILLS:
		for r in R.rank_ids():
			if R.def(k, r).get("trial", {}).is_empty(): bad.append("%s:%s" % [k, r])
	check(bad.is_empty(), "every skill has a trial for every rank %s" % [bad])
	check(R.min_lv("proven") == int(cfg["routine_cap"]) + 1 and R.rank_of(int(cfg["routine_cap"])) == "" and R.rank_of(R.min_lv("master")) == "master", "ranks are bands of levels above the routine cap")
	var u = sim.living().filter(func(o): return o.lv("forage") < 4)[0]
	for i in 200: sim.gain_xp(u, "forage", 50.0)
	check(u.lv("forage") == int(cfg["routine_cap"]) and R.trial_open(u, "forage"), "routine work alone stops at Lv.%d, trial open (Lv.%d)" % [int(cfg["routine_cap"]), u.lv("forage")])
	var p = sim.living().filter(func(o): return o != u and o.lv("craft") < 4)[0]
	p.skills["craft"]["lv"] = int(cfg["routine_cap"])
	p.skills["craft"]["xp"] = 0.0
	R.deed(p, "masterpiece")
	check(R.rank(p, "craft") == "proven", "at the top of the band the deed alone is the door: no more XP needed")
	var q = sim.living().filter(func(o): return o != u and o != p and o.lv("craft") < 4)[0]
	q.skills["craft"]["lv"] = int(cfg["routine_cap"])
	var gr = sim.add_structure("granary", D.VILLAGE + Vector2(-220, 160), false)
	sim.complete_structure(gr, q)
	check(R.rank(q, "craft") == "proven", "raising the tribe's first granary is a Builder's trial too")
	var r2 = sim.living().filter(func(o): return o != u and o != p and o != q and o.lv("craft") < 4)[0]
	r2.skills["craft"]["lv"] = int(cfg["routine_cap"])
	sim.complete_structure(sim.add_structure("granary", D.VILLAGE + Vector2(220, 200), false), r2)
	check(R.rank(r2, "craft") == "", "only the first one counts")
	check(R.summary()["ready"].any(func(e): return e["who"] == u.name and e["skill"] == "forage"), "the summary lists who is ready for a trial")
	R.deed(u, "slay_warrior")
	check(u.lv("forage") == int(cfg["routine_cap"]), "a deed of another trial doesn't count")
	var feats0: int = sim.inv.feats.size()
	R.deed(u, "slay_wolf")
	check(R.rank(u, "forage") == "proven" and u.lv("forage") == R.min_lv("proven") and u.skills["forage"]["xp"] == 0.0, "the trial's deed makes them Proven (Lv.%d)" % u.lv("forage"))
	check(sim.inv.feats.size() == feats0 + 1 and sim.inv.feats[-1]["kind"] == "rank", "the tribe's first of a rank is an achievement")
	for i in 400: sim.gain_xp(u, "forage", 50.0)
	check(u.lv("forage") == R.cap(u, "forage") and R.rank(u, "forage") == "proven", "Proven levels stop at the top of their band until the Master trial (Lv.%d)" % u.lv("forage"))
	# deed first, then the XP fills: the rank comes when the trial opens
	var v = sim.living().filter(func(o): return o != u and o.lv("trade") < 4)[0]
	R.deed(v, "seal_deal")
	check(R.rank(v, "trade") == "", "a deed alone doesn't skip the routine levels")
	for i in 200: sim.gain_xp(v, "trade", 50.0)
	check(R.rank(v, "trade") == "proven", "the deed done earlier counts once the XP is there")
	check(sim.folk.haggle(v) > 1.0 + float(sim.RULES["folk"]["trade"]["haggle_per_lv"]) * v.lv("trade"), "a Proven trader gets the master trader's prices")
	# teaching: a crew member's first craft rank is the leader's Master trial
	var m = sim.living().filter(func(o): return o != u and o != v and R.rank(o, "craft") == "")[0]
	var app = sim.living().filter(func(o): return o != u and o != v and o != m and R.rank(o, "craft") == "")[0]
	check(R.grant(m.id, "craft") and R.rank(m, "craft") == "proven", "a game master can grant the next rank")
	for i in 400: sim.gain_xp(m, "craft", 50.0)
	R.learned_under(app, m, "craft")
	check(R.grant(app.id, "craft") and R.rank(m, "craft") == "master", "a pupil proving themselves makes their teacher a Master Builder")
	check(not R.grant(m.id, "craft") and not R.grant(-1, "craft") and not R.grant(m.id, "juggling"), "nothing past Master; unknown people and skills are refused")
	# the Centurion Aura reads the combat rank
	var a = sim.living().filter(func(o): return o.lv("combat") < 5)[0]
	var b = sim.living().filter(func(o): return o != a)[0]
	b.skills["combat"]["lv"] = 0
	b.pos = a.pos + Vector2(10, 0)
	var d0: float = sim.unit_def(a)
	b.skills["combat"]["lv"] = R.min_lv(sim.RULES["skills"]["aura"]["rank"])
	check(sim.unit_def(a) > d0, "a Blooded Warrior nearby gives the Centurion Aura")
	# what ranks unlock (the gates), switched on
	var g = _new_sim()
	g.ranks.gates = true
	for o in g.living():
		for k in D.SKILLS: o.skills[k]["lv"] = mini(o.skills[k]["lv"], 4)
	var hut = g.add_structure("hut", D.VILLAGE + Vector2(260, 40), true)
	g.stock["wood"] = 500; g.stock["stone"] = 500
	var why: String = g.upgrade(hut.id, "large_hut")
	check(why == g.ranks.block("fine_craft") and why != "", "no Proven crafter: no upgrades (%s)" % why)
	g.techs["bronze"] = true; g.stock["copper"] = 5; g.stock["tin"] = 5
	g.add_structure("smelter", D.VILLAGE + Vector2(-260, 40), true)
	check(not g.has_bronze(), "no Proven crafter: no bronze, even with a smelter and ore")
	var smith = g.living()[0]
	smith.skills["craft"]["lv"] = g.ranks.min_lv("proven")
	check(g.has_bronze() and g.upgrade(hut.id, "large_hut") == "", "a Proven crafter opens upgrades and bronze")
	smith.skills["craft"]["lv"] = 4
	check(not g.has_bronze(), "when the only Proven crafter is gone, bronze stops")
	var w = g.living()[1]
	check(g.appoint_block(w, "warchief") == "rank" and not g.ranks.may(w, "lead_war"), "War Chief and war leaders need a Blooded Warrior")
	w.skills["combat"]["lv"] = g.ranks.min_lv("proven")
	check(g.appoint_block(w, "warchief") == "" and g.ranks.may(w, "lead_war"), "a Blooded Warrior can be War Chief and lead a war party")
	var cap0: int = g.ox_cap()
	g.add_structure("aurochs_pen", D.VILLAGE + Vector2(0, 300), true)
	var per: int = g.ox_cap() - cap0
	g.living()[2].skills["forage"]["lv"] = g.ranks.min_lv("master")
	check(g.ox_cap() - cap0 == per + int(g.ranks.gate("big_pens")["add"]) and g.ranks.tribe_can("tame"), "a Master forager: bigger pens, and calves can be tamed")
	check(g.ranks.summary()["gates"]["fine_craft"] == false and g.ranks.summary()["gates"]["big_pens"], "the summary shows which gates are open")
	var lost: Array = []
	g.techs["fire"] = true
	var keeper = g.living()[3]
	keeper.skills["lore"]["lv"] = g.ranks.min_lv("master")
	var only = g.living()[4]
	for id in g.evo.knowers: g.evo.knowers[id] = {}
	g.evo.knowers["fire"][only.id] = true
	g.evo.oral_tradition = true
	g.evo.codified = false
	only.dead = true
	g.evo.on_death(only)
	check(g.has_tech("fire"), "a living lore Master keeps a secret whose last knower died")
	# the naming rite at the fire, and the feathers
	var n = _new_sim()
	var hero = n.living().filter(func(o): return o.lv("trade") < 4)[0]
	hero.pos = D.VILLAGE + Vector2(40, 0)
	hero.epithet = ""
	hero.morale = 40.0
	check(n.ranks.marks(hero).is_empty(), "no rank, no feather")
	n.ranks.grant(hero.id, "trade")
	check(n.ranks.rites.size() == 1 and not n.folk.festival_on(), "a rank-up waits for its rite")
	n.ranks.update(0.05)
	check(n.ranks.rites.size() == 1 or n.is_day_part("dusk"), "the rite waits for dusk")
	var guard := 0
	while not n.is_day_part("dusk") and guard < 4000:
		n.time += 1.0
		guard += 1
	n.ranks.update(0.05)
	check(n.ranks.rites.is_empty() and n.folk.festival_on(), "at dusk the tribe dances the rite by the fire")
	check(hero.morale > 40.0 and hero.epithet == n.ranks.def("trade", "proven")["title"], "the named one is lifted and takes the title as an epithet")
	check(n.ranks.marks(hero).size() == 1 and not n.ranks.marks(hero)[0]["master"], "a Proven trader wears one feather")

func test_seal() -> void:
	print("\n== Sealing a contract in one operation (contracts.seal) ==")
	var sim = _new_sim()
	var u = sim.contracts.available_helpers()[0]
	var r: Dictionary = sim.contracts.seal(u, "settle", "Found a new settlement")
	check(r["ok"] and r["contract"] != null and r["contract"].leader_id == u.id, "with no reply the offline persona plans it, and it is sealed (%s)" % [r["notes"]])
	check(not sim.contracts.seal(u, "settle")["ok"], "someone already on a contract can't lead another")
	var v = sim.contracts.available_helpers()[0]
	check(not sim.contracts.seal(v, "juggling")["ok"] and not sim.contracts.seal(null, "settle")["ok"], "unknown kinds and nobody are refused")
	var w = sim.contracts.available_helpers()[0]
	var plan: Dictionary = sim.contracts.sanitize(preload("res://scripts/persona_engine.gd").propose(sim.contracts.negotiation_ctx(w, "", {}, false, "", {}, [], "research"))["blueprint"], {}, w)["blueprint"]
	var r2: Dictionary = sim.contracts.seal(w, "research", "Seek wisdom", {}, plan)
	check(r2["ok"] and r2["contract"].kind == "research", "a plan given as the reply (an LLM's or a game master's) is sanitized and sealed")
	for id in sim.rivals.clans: sim.rivals.clans[id]["met"] = true
	sim.ranks.gates = true
	var x = sim.contracts.available_helpers().filter(func(o): return o.lv("combat") < 5)[0]
	var r3: Dictionary = sim.contracts.seal(x, "war", "Raid", {"kind": "war", "target": sim.rivals.clans.keys()[0], "objective": "loot"})
	check(not r3["ok"] and r3["notes"][0] == sim.ranks.block("lead_war", x), "only a Blooded Warrior may lead a war party (%s)" % [r3["notes"]])

func test_forecast() -> void:
	print("\n== The odds before sealing (contracts.forecast, make_it_fun A0) ==")
	var sim = _new_sim()
	var CS = sim.contracts
	for junk in [null, "x", 3, {}, {"abort_conditions": "enemy_attack"}, {"kind": "juggling", "abort_conditions": [1, null, "hp_below_x%"]}]:
		var fj: Dictionary = CS.forecast(junk)
		check(fj["risk"] >= 0.0 and fj["risk"] <= 1.0 and fj["words"] is String, "junk plans read as no known risk (%s)" % [junk])
	var u = CS.available_helpers()[0]
	var plan := {"kind": "settle", "abort_conditions": ["enemy_attack"]}
	var site: Vector2 = CS.plan_site(plan)
	var f0: Dictionary = CS.forecast(plan, u)
	var p = sim.spawn_predator(site + Vector2(60, 0))
	check(sim.is_explored(site) or CS.forecast(plan, u)["risk"] == f0["risk"], "a beast no one has seen does not count (fog of war)")
	sim.reveal(site, 900.0)
	var f1: Dictionary = CS.forecast(plan, u)
	var beast_text: String = CS._fc_text("beasts") % 1
	check(f1["reasons"][0]["id"] == "enemy_attack" and f1["reasons"][0]["text"] == beast_text and f1["words"].contains(beast_text), "a seen beast is named in the odds (%s)" % f1["words"])
	p.dead = true
	var f2: Dictionary = CS.forecast(plan, u)
	check(f1["risk"] > f2["risk"], "and raises the risk (%d%% with it, %d%% without)" % [f1["pct"], f2["pct"]])
	# the season: blizzards in winter
	sim.hz.level = "normal"
	var dplan := {"kind": "settle", "abort_conditions": ["natural_disaster"]}
	sim.time = D.DAY_LEN * sim.hz.SEASON_DAYS * 1 + 5.0 # summer
	var summer: float = CS.forecast(dplan, u)["risk"]
	sim.time = D.DAY_LEN * sim.hz.SEASON_DAYS * 3 + 5.0 # winter
	var fw: Dictionary = CS.forecast(dplan, u)
	check(fw["risk"] > summer + 0.2 and fw["reasons"][0]["text"] == CS._fc_text("blizzard"), "winter brings blizzard odds (%d%% vs %d%% in summer)" % [fw["pct"], roundi(summer * 100)])
	# the number is the tribe's; the temperament only colours the words
	var a = sim.living().filter(func(o): return sim.arch(o) == "warrior")[0]
	var b = sim.living().filter(func(o): return sim.arch(o) == "cautious")[0]
	var fa: Dictionary = CS.forecast(dplan, a)
	var fb: Dictionary = CS.forecast(dplan, b)
	check(fa["risk"] == fb["risk"] and fa["words"] != fb["words"], "a warrior and a cautious leader read the same odds in their own words")
	# a wounded leader
	var wplan := {"kind": "settle", "abort_conditions": ["hp_below_40%"]}
	var fine: float = CS.forecast(wplan, u)["risk"]
	u.hp = u.max_hp * 0.45
	var fh: Dictionary = CS.forecast(wplan, u)
	check(fh["risk"] > fine and fh["reasons"][0]["text"] == CS._fc_text("hurt"), "a leader who is already hurt says so")
	u.hp = u.max_hp
	# the negotiation sees it, and a sealed contract keeps it
	var ctx: Dictionary = CS.negotiation_ctx(u, "", {}, false)
	check(ctx["forecast"].has("risk_pct") and ctx["forecast"]["words"] != "", "the leader's negotiation context carries the odds (%s)" % ctx["forecast"]["words"])
	var r: Dictionary = CS.seal(u, "settle", "Found a settlement")
	var c = r["contract"]
	check(r["ok"] and c.forecast.has("risk") and c.events.any(func(e): return e.contains(c.forecast["words"])), "a sealed contract keeps the odds it was sealed on")
	check(CS.summary(c)["forecast_at_sealing"]["risk_pct"] == c.forecast["pct"], "and its summary reports them")

func test_field_log() -> void:
	print("\n== The leader's field log (make_it_fun A1) ==")
	var sim = _new_sim()
	var CS = sim.contracts
	var u = CS.available_helpers()[0]
	var c = CS.seal(u, "settle", "Found a settlement")["contract"]
	c.status = "executing"
	var name: String = tr(u.name)
	var n0: int = c.events.size()
	c.progress = 0.3
	CS._field_log(c, 0.1)
	check(c.events.size() == n0 + 1 and c.events[0].contains(name), "a quarter done: the leader says so (%s)" % c.events[0])
	CS._field_log(c, 0.1)
	check(c.events.size() == n0 + 1, "once per milestone")
	c.progress = 0.55
	CS._field_log(c, 0.1)
	var top: String = c.forecast["reasons"][0]["id"]
	var quiet: Array = CS.LOG["log"]["talk"]["quiet:" + top].map(func(t): return tr(t))
	check(quiet.any(func(t): return c.events[0].contains(t)), "halfway with no trouble: a callback to the forecast (%s)" % c.events[0])
	var n1: int = c.events.size()
	CS._field_log(c, float(CS.LOG["log"]["chatter_secs"]) + 1.0)
	check(c.events.size() == n1 + 1, "after a quiet stretch the leader chatters (%s)" % c.events[0])
	CS._field_log(c, 1.0)
	check(c.events.size() == n1 + 1, "but not every tick")
	# a crew member hurt
	var mate = CS.crew(c)[1] if CS.crew(c).size() > 1 else u
	mate.hp = mate.max_hp * 0.3
	CS._field_log(c, 0.1)
	check(c.events[0].contains(tr(mate.name)), "a near miss is noticed (%s)" % c.events[0])
	mate.hp = mate.max_hp
	# the trouble comes: foreseen or not, the leader says which, in the chronicle too
	c.plan["abort_conditions"] = ["enemy_attack"]
	sim.spawn_predator(c.site + Vector2(20, 0))
	check(CS._check_aborts(c), "a beast at the site interrupts the contract")
	var key: String = "foreseen:enemy_attack" if CS.foresaw(c, "enemy_attack") else "unforeseen"
	var said: Array = CS.LOG["log"]["talk"][key].map(func(t): return tr(t))
	check(c.events.any(func(e): return said.any(func(t): return e.contains(t))), "the leader calls back to the odds (%s)" % key)
	check(sim.log_lines.any(func(l): return said.any(func(t): return l["text"].contains(t))), "and the chronicle hears it")
	var cut: Dictionary = c.forecast.duplicate(true)
	c.forecast = {"reasons": [{"id": "natural_disaster", "score": 0.5, "text": ""}]}
	check(not CS.foresaw(c, "enemy_attack") and CS.foresaw(c, "natural_disaster"), "foresaw() is about the reasons the leader named")
	c.forecast = cut
	check(CS.field_say(null, "chatter") == "" and CS.field_say(c, "no_such_trigger") == "", "unknown triggers and no contract say nothing")

func test_outpost_interrupts() -> void:
	print("\n== Fewer needless outpost pauses ==")
	var sim = _new_sim()
	var CS = sim.contracts
	var u = CS.available_helpers()[0]
	var c = CS.seal(u, "settle", "Found a settlement")["contract"]
	c.status = "executing"
	c.plan["abort_conditions"] = ["natural_disaster", "hp_below_50%", "enemy_attack"]
	var reach: float = float(sim.nat.C["flood"]["contract_reach"])
	for m in CS.crew(c): m.pos = c.site + Vector2(0, 0)
	var far: bool = D.river_dist(c.site) >= reach
	sim.time += 1.0
	sim.flags["flood_active"] = sim.time
	check(not far or not CS._check_aborts(c), "a flood doesn't stop a crew far from the river (%.0f from it)" % D.river_dist(c.site))
	var bank: Vector2 = D.nearest_river_point(c.site)
	for m in CS.crew(c): m.pos = bank + (c.site - bank).normalized() * (reach * 0.5)
	check(CS._check_aborts(c) and c.abort_reason == "natural_disaster", "but stops one working on the bank")
	CS.resolve(c, "shelter")
	c.status = "executing"
	sim.time += float(sim.nat.C["flood"]["length"]) + 1.0
	check(not CS.flood_reaches(c), "and only while the flood lasts")
	# a wound in a fight the chieftain ordered: the leader decides, no pause
	for m in CS.crew(c): m.pos = c.site
	c.abort_reason = "enemy_attack"
	CS.resolve(c, "hold")
	c.status = "executing"
	var ld = CS.leader(c)
	ld.hp = ld.max_hp * 0.3
	var n: int = c.interruptions
	var paused: bool = CS._check_aborts(c)
	var eff: String = CS.LOG["judged"]["leader_wounded"]["by_arch"][sim.arch(ld)]
	check(not paused and c.interruptions == n and c.events.any(func(e): return e.contains(CS.effect_text(eff))), "a wound in the ordered fight is the leader's call (%s), no pause" % eff)
	c.flags["fight_t"] = -1e9
	c.abort_cooldowns.clear()
	c.resting_ids.erase(ld.id)
	check(CS._check_aborts(c) and c.abort_reason == "leader_wounded", "a wound out of the blue still wakes the chieftain")

func test_autumn_decision() -> void:
	print("\n== The autumn decision and the kinds of winter (make_it_fun B1/B2) ==")
	var sim = _new_sim()
	var hz = sim.hz
	hz.level = "normal"
	var season_len: float = D.DAY_LEN * hz.SEASON_DAYS
	sim.time = season_len * 2 + 1.0 # autumn of year 1
	hz.season_seen = 1
	hz._season_news()
	check(hz.winter_kind in hz.winters()["kinds"] and hz.winter_signs.size() == int(hz.winters()["signs_read"]) and hz.pending == "autumn", "autumn: the director picks the winter (%s) and the elders read %d signs" % [hz.winter_kind, hz.winter_signs.size()])
	check(not hz.summary().has("winter_kind") and not str(hz.summary()).contains(hz.winter_kind + "\""), "the kind stays hidden from the players' and leaders' view")
	sim.oxen = 0
	sim.check_events()
	check(sim.pending_event == "autumn", "the autumn council is posed")
	var view: Dictionary = sim.event_def("autumn")
	check(view["text"].contains(tr(hz.winter_signs[0]["text"])), "it quotes the signs")
	var labels: Array = view["options"].map(func(o): return o["label"])
	var si: int = labels.find(tr("Slaughter the oxen"))
	check(si >= 0 and not view["options"][si].get("enabled", true), "no oxen, no slaughter")
	sim.oxen = 2
	view = sim.event_def("autumn")
	check(view["options"][si].get("enabled", true), "with oxen, the slaughter can be chosen")
	sim.stock["wood"] = 60.0
	var smoke: int = labels.find(tr("Smoke and store the meat"))
	sim.resolve_event("autumn", smoke)
	check(is_equal_approx(float(hz.winter_prep.get("spoil", 1.0)), 0.4) and sim.stock["wood"] <= 40.0, "smoking the meat costs wood and readies the stores")
	# winter: the kind and the preparation work together
	check(hz.set_winter("lean") and not hz.set_winter("nonsense"), "a game master can set the coming winter")
	sim.time = season_len * 3 + 1.0
	hz._season_news()
	check(is_equal_approx(hz.winter_mod("spoil"), 1.3 * 0.4), "in winter: lean (x1.3) and smoked (x0.4) stores rot at x%.2f" % hz.winter_mod("spoil"))
	check(hz.winter_mod("food") < 1.0 and sim.log_lines.any(func(l): return l["text"] == tr(hz.winter_def()["arrive"])), "a lean winter yields less, and the tribe hears what kind has come")
	hz.set_winter("white")
	sim.director.on = true
	sim.director.tension = 999.0
	check(sim.director.allow("blizzard") and not sim.director.allow("wolves"), "a white winter's blizzards pass the director's cap; other hardships don't")
	sim.director.distress = true
	check(not sim.director.allow("blizzard"), "unless the tribe is in distress")
	sim.director.distress = false
	sim.director.on = false
	hz.set_winter("lean")
	hz.prepare({"cold": 0.5, "nonsense": 9, "spoil": "x"})
	check(not hz.winter_prep.has("nonsense") and hz.winter_mod("cold") == 0.5, "prepare takes only the known stats")
	sim.time = season_len * 4 + 1.0
	hz._season_news()
	check(hz.winter_kind == "" and hz.winter_prep.is_empty() and hz.winter_log[-1]["kind"] == "lean", "spring: the winter goes into the record")
	# slaughter
	sim.oxen = 2
	var f0: float = sim.stock["food"]
	check(sim.slaughter(0) == 2 and sim.oxen == 0 and sim.stock["food"] > f0, "slaughter: the oxen become meat")
	# the director's pick: no easy repeats, mercy in distress
	var counts := {}
	for i in 400:
		var k: String = sim.director.pick_winter()
		counts[k] = counts.get(k, 0) + 1
	check(counts.get("lean", 0) < counts.get("mild", 0), "last winter's kind rarely comes twice (%s)" % counts)
	sim.director.distress = true
	counts = {}
	for i in 400:
		var k: String = sim.director.pick_winter()
		counts[k] = counts.get(k, 0) + 1
	check(counts.get("mild", 0) > counts.get("white", 0) * 2, "a tribe in distress gets a mild winter more often (%s)" % counts)
	sim.director.distress = false
	# the signs: mostly true
	hz.set_winter("wolf")
	var right := 0
	var n := 0
	for i in 200:
		for s in hz._read_signs():
			n += 1
			if s["kind"] == "wolf": right += 1
	check(absf(float(right) / n - float(hz.winters()["sign_truth"])) < 0.08, "the signs are right about %d%% of the time" % roundi(100.0 * right / n))

func test_chief_ledger() -> void:
	print("\n== The rival chief remembers (rivals ledger, make_it_fun C1) ==")
	var sim = _new_sim()
	var R = sim.rivals
	R.clans["ochre"]["met"] = true
	var c: Dictionary = R.clans["ochre"]
	check(c["ledger"].is_empty() and c["temper"] != "", "a clan starts with an empty ledger and a chief's temper (%s)" % c["temper"])
	sim.time = 50.0
	var h = sim.predators.filter(func(p): return p.clan == "ochre" and p.kind == "hunter")[0]
	R.on_hunter_attacked(h)
	check(c["ledger"].size() == 1 and c["ledger"][0]["kind"] == "attacked_hunter", "our deeds are written in their ledger, dated")
	var q: String = R.quote("ochre")
	check(q.contains(tr("you attacked our hunter")) and q.begins_with(tr("today").left(1).to_upper()), "the chief brings it up, with when (%s)" % q)
	R.note("ochre", "gifts")
	R.note("nobody", "gifts")
	R.note("ochre", "no_such_kind")
	check(c["ledger"].size() == 2, "good deeds are written too; unknown clans and kinds are ignored")
	# later: the season in the words
	sim.time = D.DAY_LEN * sim.hz.SEASON_DAYS * 1 + 10.0
	check(R.when_text(50.0) == tr("last %s") % tr("Spring").to_lower(), "a season later it was 'last spring' (%s)" % R.when_text(50.0))
	# the clan's dilemmas quote it; so does the offline chief
	c["demand"] = 20
	var view: Dictionary = R.event_def("demand_ochre")
	check(view["text"].contains(tr(c["chief"])) and view["text"].contains(tr("you attacked our hunter")), "a demand quotes the ledger")
	var u = sim.unit_by_name("Linghe")
	var ctx: Dictionary = R.parley_ctx(u, "ochre", R.empty_terms(), "", [], 0)
	check(not ctx["chief"]["what_passed_between_us"].is_empty() and R.chief_reply(ctx, u)["speech"].begins_with(ctx["chief"]["bring_up"]), "the offline chief opens with it; the LLM chief gets the dated ledger")
	check(not R.summary().filter(func(x): return x["clan"] == tr(c["name"]))[0]["remembers"].is_empty(), "the summary shows what they remember")
	# a dilemma option writes in it (the "ledger" story action)
	var n: int = c["ledger"].size()
	sim.story.run([{"ledger": "paid"}], null, {"clan": "ochre"})
	check(c["ledger"].size() == n + 1 and c["ledger"][-1]["kind"] == "paid", "the ledger story action")
	# succession: a new chief, another temper, the same ledger
	var old: String = c["chief"]
	var old_temper: String = c["temper"]
	var rel: float = c["relation"]
	var nm: String = R.succeed("ochre")
	check(nm != "" and c["chief"] != old and c["temper"] != old_temper and c["ledger"].size() == n + 1, "a successor takes the seat with another temper (%s, %s) and inherits the ledger" % [nm, c["temper"]])
	check(sim.log_lines.any(func(l): return l["text"].contains(tr(old)) and l["text"].contains(tr(nm))), "the chronicle tells of it")
	check(R.quote("ochre").contains(tr(old)), "the new chief quotes the old one (%s)" % R.quote("ochre"))
	var before_reign: float = c["chief_t"]
	sim.time += float(c["reign"]) * D.DAY_LEN + 1.0
	R.update(0.05)
	check(c["chief_t"] > before_reign, "a chief's reign ends in time")
	check(sim.check_invariants().is_empty(), "invariants hold")

func test_nemesis() -> void:
	print("\n== One horizon threat: the nemesis (make_it_fun C2) ==")
	var sim = _new_sim()
	var R = sim.rivals
	sim.hz.level = "normal"
	var ochre: Dictionary = R.clans["ochre"]
	var heron: Dictionary = R.clans["heron"]
	heron["met"] = true
	heron["relation"] = 10.0
	R._pick_nemesis("heron")
	check(R.nemesis_id() == "", "a friendly clan met first is not made the nemesis")
	ochre["met"] = true
	ochre["relation"] = -10.0
	R._pick_nemesis("ochre")
	check(R.nemesis_id() == "ochre" and ochre["ledger"].any(func(e): return e["kind"] == "marked"), "a hostile martial clan met is (score %.0f), and swears it" % R.nemesis_score("ochre"))
	check(sim.log_lines.any(func(l): return l["text"].contains(tr(ochre["name"]))), "the tribe is told")
	check(not R.set_nemesis("nobody") and R.nemesis_id() == "ochre", "an unknown clan can't be made nemesis")
	# the nemesis comes more often; the others fall back
	for c in [ochre, heron]:
		c["relation"] = -40.0
		c["raid_t"] = 0.0
		c["last_demand"] = sim.time
	R._raids(ochre, 0.01)
	R._raids(heron, 0.01)
	check(ochre["raid_t"] < heron["raid_t"] * 0.8, "the nemesis's next raid comes sooner (%.0fs vs %.0fs)" % [ochre["raid_t"], heron["raid_t"]])
	# escalation by era
	sim.evo.era = 3
	ochre["warriors"] = 10
	var n0: int = sim.predators.filter(func(p): return p.clan == "ochre" and p.raid).size()
	R.launch_raid(ochre)
	var band: Array = sim.predators.filter(func(p): return p.clan == "ochre" and p.raid and not p.dead)
	check(band.size() - n0 >= 2 + int(R.feud_stage()["size_add"]), "by the third age its war bands are bigger (%d)" % (band.size() - n0))
	var f0: int = sim.inv.feats.size()
	for p in band: p.dead = true
	R._feud(ochre)
	check(sim.inv.feats.size() == f0 + 1 and ochre["first_raid_held"], "holding off its first raid is an achievement")
	# the feud ends when they are won over
	ochre["relation"] = 30.0
	R._feud(ochre)
	check(ochre["feud_over"] and R.feud_id() == "" and sim.inv.feats.size() == f0 + 2, "befriended, the feud is over (an achievement), and stays won")
	check(R.summary().any(func(x): return x["nemesis"] and x["feud_over"]), "the summary shows the nemesis and the feud's end")
	# by day 6 without a candidate, the worst clan met is chosen
	var sim2 = _new_sim()
	for id in ["heron", "tusk"]: sim2.rivals.clans[id]["met"] = true
	sim2.rivals.clans["heron"]["relation"] = 20.0
	sim2.rivals.clans["tusk"]["relation"] = 5.0
	sim2.time = D.DAY_LEN * 6 + 1.0
	sim2.rivals._pick_nemesis()
	check(sim2.rivals.nemesis_id() == "tusk", "by day 6 the worst clan met becomes the nemesis")

func test_opening() -> void:
	print("\n== The opening: a remembered find and a first-day fever (make_it_fun D1/D2) ==")
	var sim = Sim.new()
	sim.hz.level = "off"
	sim.folk.festivals = false
	sim.crisis.on = false
	sim.director.on = false
	sim.life.on = false
	sim.ranks.gates = false
	sim.new_game()
	check(not sim.rumoured.is_empty(), "an elder remembers a find (%s)" % [sim.rumoured.keys()])
	var id: String = sim.rumoured.keys()[0]
	check(sim.log_lines.any(func(l): return l["text"].contains(tr(D.FINDS[id]["name"]))), "the chronicle says so")
	var u = sim.living().filter(func(o): return o.role == "")[0]
	var base: float = sim.find_chance(u, id) / float(sim.DISC["remembered"]["chance_mult"])
	check(is_equal_approx(sim.find_chance(u, id), base * float(sim.DISC["remembered"]["chance_mult"])), "a rumoured find is noticed more easily")
	var ctx: Dictionary = sim.contracts.negotiation_ctx(u, "", {}, false, "", {}, [], "seek")
	check(ctx["seek_group"] == D.FINDS[id]["group"], "a search goes for the remembered find's kind (%s)" % ctx["seek_group"])
	var bp: Dictionary = preload("res://scripts/persona_engine.gd").propose(ctx)["blueprint"]
	var pl: Array = ctx["env"]["places_you_could_search"]
	var want: String = sim.rumoured_place(ctx["seek_group"])
	check(not pl.any(func(p): return p["kind"] == want) or pl[int(bp["place"])]["kind"] == want, "and the leader searches where the elders say it grows (%s)" % want)
	# the first day's fever
	var t := 0.0
	while sim.pending_event != "first_day" and t < 90.0:
		if sim.pending_event != "": sim.resolve_event(sim.pending_event, 0) # (other dilemmas of the day)
		sim.paused = false
		sim.tick(0.1)
		t += 0.1
	check(sim.pending_event == "first_day", "on the first day someone falls ill and the tribe must decide (at %.0fs)" % t)
	var sick = sim.unit_by_id(int(sim.flags["first_day_sick"]))
	check(sick.sick > 0 and sick.id != int(sim.rumoured.get(id, -1)), "the sick one is not the elder")
	var view: Dictionary = sim.event_def("first_day")
	check(view["text"].contains(tr(sick.name)) and view["text"].contains(tr(D.FINDS[id]["name"])), "the dilemma names the sick one and the remedy")
	var r: Dictionary = sim.resolve_event("first_day", 0)
	check(r.get("open_seek", false), "searching for the remedy opens a search contract")
	sim.discover_find(id, u, u.pos)
	check(sim.rumoured.is_empty(), "once found, it is no longer a rumour")
	sim.check_events()
	check(sim.pending_event == "", "the fever is posed only once")
	sim.dispose()

func test_contract_events() -> void:
	print("\n== Small happenings the leader settles (make_it_fun A2/A3) ==")
	var sim = _new_sim()
	var CS = sim.contracts
	var u = CS.available_helpers()[0]
	var c = CS.seal(u, "settle", "Found a settlement", {"crew_size": 4})["contract"]
	c.status = "executing"
	c.progress = 0.5
	var food: float = sim.stock["food"]
	var line: String = CS.happen(c, "rations")
	check(line != "" and c.events[0].ends_with(line) and sim.log_lines.any(func(l): return l["text"].contains(line)), "an event happens and the leader's choice is told (%s)" % line)
	check(sim.stock["food"] < food or CS.crew(c).any(func(o): return o.morale < 100.0), "and it costs something")
	check(CS.happen(c, "rations") == "", "each event once per contract")
	check(not sim.paused, "nothing pauses")
	# friction: only between rivals on the crew
	var cr: Array = CS.crew(c)
	var quarrel: Dictionary = CS.LOG["events"]["list"].filter(func(e): return e["id"] == "quarrel")[0]
	for a in cr:
		for b in cr: if a != b: sim.life.set_bond(a, b, 0.0)
	check(CS.event_vars(c, quarrel).is_empty(), "no rivals on the crew, no quarrel")
	sim.life.set_bond(cr[0], cr[1], -50.0)
	sim.life.set_bond(cr[1], cr[0], -50.0)
	var v: Dictionary = CS.event_vars(c, quarrel)
	check(not v.is_empty() and v["a"] in [tr(cr[0].name), tr(cr[1].name)], "two rivals on the crew can quarrel (%s, %s)" % [v.get("a", ""), v.get("b", "")])
	check(CS.happen(c, "quarrel").contains(tr(cr[0].name)), "and the leader settles it")
	check(sim.story.people("ids:%d,%d" % [cr[0].id, cr[1].id]).size() == 2, "the ids: people spec")
	# the leader's temper weighs the choice
	var wasps: Dictionary = CS.LOG["events"]["list"].filter(func(e): return e["id"] == "wasps")[0]
	var through: String = sim.story.text(wasps["options"][1]["result"], {"one": "X"}).left(6)
	var bold := 0
	var ld = CS.leader(c)
	ld.traits[0] = "belligerent"
	for i in 40:
		c.said.erase("ev_wasps")
		if CS.happen(c, "wasps").contains(tr(wasps["options"][1]["label"])): bold += 1
	check(bold >= 22, "a warrior leader mostly works through the wasps (%d of 40)" % bold)
	# the roll
	var had := func(): return c.said.keys().filter(func(k): return str(k).begins_with("ev_") and k != "ev_t").size()
	var n: int = had.call()
	for i in 30:
		c.said["ev_t"] = 0.0
		CS._events(c, 1.0)
	check(had.call() > n, "events come on their own as the work goes on")
	check(sim.check_invariants().is_empty(), "invariants hold")

func test_lookout_and_smokehouse() -> void:
	print("\n== The lookout tower and the smokehouse (make_it_fun I, first buildings) ==")
	var sim = _new_sim()
	check(D.STRUCTURES.has("lookout_tower") and D.STRUCTURES.has("smokehouse"), "both are building types")
	# the smokehouse: one slows the rot, a second adds nothing
	check(sim.inv.mul("spoil") == 1.0, "no smokehouse, no effect")
	sim.add_structure("smokehouse", D.VILLAGE + Vector2(-160, 120), true)
	check(is_equal_approx(sim.inv.mul("spoil"), 0.6), "a smokehouse: stored food rots at 60%")
	sim.add_structure("smokehouse", D.VILLAGE + Vector2(-220, 160), true)
	check(is_equal_approx(sim.inv.mul("spoil"), 0.6), "a second adds nothing")
	# the tower: sees far and calls out a wolf pack
	var far: Vector2 = D.VILLAGE + Vector2(0, 700)
	sim.add_structure("lookout_tower", D.VILLAGE + Vector2(0, 260), true)
	sim.fog_update()
	check(sim.is_explored(far), "the tower reveals the land far around it")
	var w = sim.spawn_predator(D.VILLAGE + Vector2(40, 650), D.VILLAGE)
	sim.hz.make_wolf(w)
	var n: int = sim.alerts.size()
	sim.fog_update()
	check(w.spotted and sim.alerts.size() > n, "a wolf pack in its sight is called out")
	sim.fog_update()
	check(sim.alerts.size() == n + 1, "once")
	var h = sim.predators.filter(func(p): return p.kind == "hunter")[0]
	h.pos = D.VILLAGE + Vector2(0, 600)
	sim.fog_update()
	check(not h.spotted, "peaceful hunters are not called out")

func test_temple_and_longhouse() -> void:
	print("\n== Era-2 upgrades: shrine -> temple -> altar, large hut -> longhouse (make_it_fun I) ==")
	var sim = _new_sim()
	sim.stock["wood"] = 500.0
	sim.stock["stone"] = 100.0
	var shrine = sim.add_structure("totem_shrine", D.VILLAGE + Vector2(-150, 140), true)
	var ups: Array = sim.upgrades_for(shrine)
	check(ups.size() == 1 and ups[0]["to"] == "temple" and ups[0]["why"] == tr("Requires the %s") % tr(D.ERA_NAMES[2]), "a shrine becomes a temple, once the second age has come (%s)" % str(ups))
	check(sim.struct_block("temple") != "" and sim.can_place("temple", D.VILLAGE + Vector2(300, 300)) != "", "no temple before the second age")
	sim.evo.era = 2
	check(sim.struct_block("temple") == "" and sim.upgrade(shrine.id, "temple") == "", "in the second age the upgrade starts")
	shrine.reno = false
	shrine.type = "temple"
	check(sim.upgrades_for(shrine)[0]["to"] == "grand_altar", "and a temple becomes the grand altar")
	var p: Vector2 = shrine.pos + Vector2(40, 0)
	check(sim.ritual_mult(p) == 2.0 and sim.ritual_mult(D.VILLAGE + Vector2(900, 900)) == 1.0, "rituals by the temple give twice the lore")
	# the longhouse: those who sleep under one roof grow closer
	var lh = sim.add_structure("longhouse", D.VILLAGE + Vector2(160, -160), true)
	var a = sim.living()[0]
	var b = sim.living()[1]
	sim.life.set_bond(a, b, 0.0)
	sim.life.set_bond(b, a, 0.0)
	for u in [a, b]:
		u.sleeping = true
		u.bed_id = lh.id
	var b0: float = sim.life.bond(a, b)
	for i in 100: sim._hearths(0.1)
	var grew: float = sim.life.bond(a, b) - b0
	var hb: float = float(D.STRUCTURES["longhouse"]["hearth_bond"])
	check(grew > 0.0 and sim.life.bond(b, a) == sim.life.bond(a, b), "two who sleep in the longhouse grow closer (%.1f)" % sim.life.bond(a, b))
	check(absf(grew - hb * 10.0) < hb * 2.5, "by hearth_bond a second, not twice that (%.2f in 10 s, ~%.2f)" % [grew, hb * 10.0])
	check(sim.pop_cap() >= int(D.STRUCTURES["longhouse"]["cap"]), "it houses 8")

func test_challenges() -> void:
	print("\n== The council's challenges (make_it_fun F) ==")
	var sim = _new_sim()
	var CH = sim.challenges
	CH.on = true
	sim.hz.level = "normal"
	var season_len: float = D.DAY_LEN * sim.hz.SEASON_DAYS
	sim.time = season_len * 2 + 10.0 # autumn of year 1
	CH.update(1.0)
	check(CH.offered == "winter_no_deaths", "in autumn the council proposes: no one dies this winter (%s)" % CH.offered)
	sim.check_events()
	check(sim.pending_event == "challenge", "it is put to the chieftain")
	var view: Dictionary = sim.event_def("challenge")
	check(view["text"].contains(tr(CH.def("winter_no_deaths")["say"])) and view["options"].size() == 2, "the proposal says what and what for")
	sim.resolve_event("challenge", 0)
	check(CH.active.get("id", "") == "winter_no_deaths" and CH.summary()["active"] == "winter_no_deaths", "taken up, it is under way")
	CH.update(1.0)
	check(not CH.active.is_empty(), "it is not met at once: it must hold until spring")
	sim.time = season_len * 4 + 10.0 # spring
	var f0: int = sim.inv.feats.size()
	var mood0: float = sim.folk.mood
	CH.check_t = 0.0
	CH.update(1.0)
	check(CH.done.get("winter_no_deaths", "") == "met" and sim.inv.feats.size() == f0 + 1 and sim.folk.mood > mood0, "spring and no one died: met, an achievement and its reward")
	# a challenge that fails
	sim.time = season_len * 6 + 10.0 # autumn again
	CH.done.erase("winter_no_deaths")
	check(CH.offer("winter_no_deaths") and CH.accept("winter_no_deaths"), "a game master can offer and take one up")
	sim.living()[2].dead = true
	CH.check_t = 0.0
	CH.update(1.0)
	check(CH.done["winter_no_deaths"] == "failed" and CH.active.is_empty(), "a death fails it")
	# goals: a friend among the clans, an outpost since it was taken up
	sim.rivals.clans["heron"]["met"] = true
	check(CH.offer("befriend") and CH.accept("befriend"), "befriend a clan")
	sim.rivals.clans["heron"]["relation"] = 30.0
	CH.check_t = 0.0
	CH.update(1.0)
	check(CH.done.get("befriend", "") == "met", "a friendly clan meets it")
	check(CH.offer("outpost") and CH.accept("outpost"), "an outpost within 4 days")
	check(CH.summary()["days_left"] > 3.9, "the HUD sees the days left (%.1f)" % CH.summary()["days_left"])
	var k = sim.contracts.seal(sim.contracts.available_helpers()[0], "settle", "")["contract"]
	CH.check_t = 0.0
	CH.update(1.0)
	check(not CH.done.has("outpost"), "a contract under way is not yet an outpost")
	k.status = "done"
	CH.check_t = 0.0
	CH.update(1.0)
	check(CH.done.get("outpost", "") == "met", "a finished outpost meets it")
	# declining
	check(CH.offer("temple"), "offered")
	CH.resolve("challenge", 1)
	check(CH.done["temple"] == "declined" and CH.offered == "" and CH.active.is_empty(), "the council lets it pass, and does not ask again")
	check(not CH.offer("nonsense"), "an unknown challenge can't be offered")

func test_last_stand_and_heritage() -> void:
	print("\n== The last stand and heritage (make_it_fun E) ==")
	var sim = _new_sim()
	sim.time = D.DAY_LEN * 3 + 5.0
	for u in sim.living().slice(3): u.dead = true
	check(sim.story.holds({"pop_below": 4}) and not sim.story.holds({"pop_below": 3}), "pop_below: fewer than N alive")
	sim.check_events()
	check(sim.pending_event == "last_stand", "with 3 left, the last stand is posed")
	var view: Dictionary = sim.event_def("last_stand")
	check(view["options"].size() == 3, "hold the fire, join friends, or bow to our enemies")
	# no friend: joining is not possible, holding is
	var r: Dictionary = sim.resolve_event("last_stand", 1)
	check(sim.legacy.pending == "" and not sim.legacy.achieved.has("merged"), "with no clan to take us in, the tribe stays")
	check(sim.flags.has("last_stand"), "posed once")
	# with a friend: the merged ending, a legacy path of its own
	sim.rivals.clans["heron"]["met"] = true
	sim.rivals.clans["heron"]["relation"] = 30.0
	check(sim.legacy.refuge() == "heron", "a friendly clan would take us in")
	sim.flags.erase("last_stand")
	sim.check_events()
	sim.resolve_event("last_stand", 1)
	check(sim.legacy.pending == "merged" and sim.legacy.merged_with == "heron", "the last of the tribe join the Heron: the merged ending")
	var ev: Dictionary = sim.event_def("merged")
	check(ev["text"].contains(tr(sim.rivals.clans["heron"]["name"])) and ev["options"].size() == 1, "its own ending text, and the chronicle ends")
	var ctx: Dictionary = sim.legacy.saga_ctx("merged")
	check(sim.legacy.saga_offline(ctx).begins_with(tr(sim.legacy.C["merged"]["opening"])), "and its own saga")
	var h: Dictionary = sim.legacy.heritage()
	check(h["ending"] == "merged" and h["clan"] == "heron" and h["hero"] != "", "the heritage record: who, how (%s)" % str(h))
	# the next chronicle remembers
	var nxt = Sim.new()
	nxt.hz.level = "off"
	nxt.opening = false
	nxt.challenges.on = false
	nxt.heritage = h
	var rel0: float = float(D.RIVALS.filter(func(c): return c["id"] == "heron")[0]["start"])
	nxt.new_game()
	var lm: Array = nxt.landmarks.filter(func(l): return l["id"] == "old_fire")
	check(lm.size() == 1 and lm[0]["name"].contains(tr(h["hero"])) and D.home_side(lm[0]["pos"]), "the old fire stands as a landmark on our side of the water")
	check(nxt.rivals.clans["heron"]["relation"] > rel0 and nxt.rivals.clans["heron"]["ledger"].any(func(e): return e["kind"] == "kin"), "the Heron remember their kin")
	check(nxt.log_lines.any(func(l): return l["text"].contains(tr(h["hero"]))), "the elders tell of them")
	nxt.dispose()

func test_era3_buildings() -> void:
	print("\n== Era-3 buildings: stone wall, trading post, the altar's master (make_it_fun I) ==")
	var sim = _new_sim()
	sim.stock["wood"] = 800.0
	sim.stock["stone"] = 400.0
	var ring: Array = sim.walls.ring("palisade", D.VILLAGE, 200.0, "village", true)
	var pal = ring[0]
	var ups: Array = sim.upgrades_for(pal)
	check(ups.size() == 1 and ups[0]["to"] == "stone_wall" and ups[0]["why"] != "", "a palisade can become a stone wall, from the third age (%s)" % str(ups))
	sim.evo.era = 3
	ups = sim.upgrades_for(pal)
	var small = sim.walls.lay("palisade", [D.VILLAGE + Vector2(1500, 0), D.VILLAGE + Vector2(1530, 0)], false, "village", true)[0]
	var su: Array = sim.upgrades_for(small)
	check(ups[0]["why"] == "" and ups[0]["stone"] > su[0]["stone"], "in the third age; a longer piece of wall costs more stone (%d vs %d)" % [ups[0]["stone"], su[0]["stone"]])
	for w in ring: w.type = "stone_wall"
	sim.buildings_changed()
	check(sim.wall_def(D.VILLAGE + Vector2(20, 0)) == 6.0 and not sim.hit_by(pal, "wildfire"), "inside the stone wall +6 DEF, and it does not burn")
	# trading post
	check(sim.inv.mul("trade_rate") == 1.0, "no trading post, the usual prices")
	sim.add_structure("trading_post", D.VILLAGE + Vector2(-200, 180), true)
	check(is_equal_approx(sim.inv.mul("trade_rate"), 1.25) and sim.inv.mul("trade_every") < 1.0, "a trading post: traders come sooner and pay better")
	# the grand altar needs a Master Builder
	sim.ranks.gates = true
	sim.techs["totems"] = 1
	check(sim.struct_block("grand_altar") == sim.ranks.block("great_works") and sim.struct_block("grand_altar") != "", "no Master Builder, no grand altar (%s)" % sim.struct_block("grand_altar"))
	var u = sim.living()[0]
	sim.ranks.grant(u.id, "craft")
	sim.ranks.grant(u.id, "craft")
	check(sim.struct_block("grand_altar") == "", "with a Master Builder it can be raised")
func test_careers() -> void:
	print("\n== Careers emerge as the tribe develops (config/careers.json) ==")
	var sim = _new_sim()
	var K = sim.careers
	K.on = true
	for p in sim.predators: p.fled = true
	var cfg: Dictionary = preload("res://scripts/config.gd").load_cfg("careers")
	var bad: Array = []
	for id in K.ids():
		var d: Dictionary = K.def(id)
		if not d.get("skill", "") in D.SKILLS or d.get("from", {}).is_empty() or not _Story.bad_keys(d.get("open", {}), _Story.COND_TYPES).is_empty(): bad.append(id)
	check(bad.is_empty(), "every career has a skill, a calling and a well-formed opening %s" % [bad])
	var n: int = K.adults().size()
	check(K.places() == (0 if n < int(cfg["min_pop"]) else floori(n * float(cfg["share"]["1"]))), "specialist places follow the tribe's size (%d of %d)" % [K.places(), n])
	sim.techs.erase("tools")
	check(not K.is_open("woodcutter") and K.block(sim.living()[0], "woodcutter") == "closed", "before stone tools nobody can live by the axe")
	var u = sim.living().filter(func(o): return o.role == "")[0]
	u.calling["woodcutter"] = float(cfg["take"]) * 2.0
	K.update(1.1)
	check(u.career == "", "a strong calling waits while the trade is closed")
	sim.techs["tools"] = true
	var feats0: int = sim.inv.feats.size()
	K.update(1.1)
	check(K.opened.has("woodcutter"), "the tribe notes when a trade first opens")
	check(u.career == "woodcutter", "with tools, the one who has chopped most becomes a Woodcutter")
	check(sim.inv.feats.size() == feats0 + 1 and sim.inv.feats[-1]["kind"] == "career", "the tribe's first of a trade is an achievement")
	var v = sim.living().filter(func(o): return o != u and o.role == "")[0]
	v.calling = {"woodcutter": float(cfg["take"]) * 1.1, "stonecutter": float(cfg["take"])}
	K.update(1.1)
	check(v.career == "", "a calling that isn't clearly theirs doesn't make a career")
	# the calling grows from the work itself
	var w = sim.living().filter(func(o): return o != u and o != v and o.role == "")[0]
	w.calling.clear()
	sim.assign_gather(w, "wood")
	for i in 400: sim.tick(0.05)
	check(float(w.calling.get("woodcutter", 0.0)) > 0.0 and not w.calling.has("hunter"), "chopping grows the woodcutter's calling (%s)" % str(w.calling))
	# a career's work goes faster and they go to it by themselves
	var tree = sim.find_node("wood", u.pos, D.region_at(u.pos), 5000.0)
	sim.assign_gather(u, "wood", {"node_id": tree.id})
	u.doing = "chop"
	check(is_equal_approx(K.work_mult(u), float(cfg["work_mult"])), "a Woodcutter chops %.2fx as fast" % K.work_mult(u))
	u.job = {}
	u.doing = ""
	check(is_equal_approx(K.work_mult(u), 1.0), "away from their trade they are like anyone")
	u.pos = u.home
	K.next_try.erase(u.id) # (earlier ticks may have looked and found their trade not worth it)
	sim.time = 10.0
	check(not K.self_work(u), "a moment's rest first")
	sim.time += float(cfg["idle_secs"]) + 0.1
	_only_wood_wanted(sim) # (their trade is their best work: the one rule)
	check(K.self_work(u) and u.job.get("type", "") == "gather" and u.job.get("res", "") == "wood", "then, idle by day with wood wanted, a Woodcutter goes to the trees by themselves")
	var tr_n = sim.find_node("food", u.home, D.region_at(u.home), 5000.0, ["deer"])
	check(tr_n == null or tr_n.kind == "deer", "a trade can look for its own kind of game")
	# lapsing, naming, releasing
	u.calling["woodcutter"] = float(cfg["keep"]) - 1.0
	K.update(1.1)
	check(u.career == "", "a trade they stop practising lapses")
	check(K.set_career(u.id, "no_such") == "unknown" and K.set_career(-5, "woodcutter") == "unknown", "unknown careers and people are refused")
	check(K.set_career(u.id, "artisan") in ["closed", "skill"], "a game master can't name someone to a trade the tribe doesn't have")
	check(K.set_career(u.id, "woodcutter") == "" and u.career == "woodcutter", "the chieftain can name someone to an open trade")
	check(K.set_career(u.id, "woodcutter") == "already", "naming twice does nothing")
	check(K.release(u.id) and u.career == "" and not K.release(u.id), "and release them")
	K.update(1.1)
	check(u.career == "", "a released calling doesn't come back by itself")
	sim.story.run([{"career": "woodcutter", "who": "id:%d" % u.id}], null)
	check(u.career == "woodcutter" and sim.story.holds({"career": "woodcutter"}) and not sim.story.holds({"career": "hunter"}), "story actions and conditions name trades")
	sim.story.run([{"career": "", "who": "id:%d" % u.id}, {"career": 7}], null)
	check(u.career == "", "an empty career releases; a malformed one is skipped")
	# places are limited
	for o in K.adults(): o.career = "woodcutter" if o != u else ""
	check(K.block(u, "woodcutter") in ["places", "full"], "no more places: the trade waits")
	for o in K.adults(): o.career = ""
	var kid = sim.folk.make_child("Test Kid", u)
	sim.units.append(kid)
	check(K.block(kid, "woodcutter") == "child", "children have no trade")
	# the Steward leaves them to it
	u.career = "woodcutter"
	u.calling["woodcutter"] = float(cfg["take"])
	u.job = {}
	u.pos = u.home
	_only_wood_wanted(sim) # (the trade is their best work)
	sim.appoint(sim.living().filter(func(o): return o != u and o.role == "")[0], "steward")
	sim.vice_timer = 0.0
	sim._update_vice(0.1)
	check(u.job.get("type", "") == "gather" and u.job.get("res", "") == "wood", "the Steward leaves a Woodcutter to the trees")
	var sm: Dictionary = K.summary()
	check(sm["held"].get(u.name, "") == "woodcutter" and "woodcutter" in sm["open"], "the summary says who lives by which trade")
	check(sim.evo.world_ctx().has("trades_people_live_by"), "and the LLM prompts hear of it")
	check(sim.check_invariants().is_empty(), "no invariant broken (%s)" % str(sim.check_invariants()))
	u.career = "nonsense"
	check(sim.check_invariants().size() == 1, "an unknown career is caught")

func test_hungry_sickness() -> void:
	print("\n== Sickness hits a hungry camp (events.json sickness) ==")
	var cs: Dictionary = preload("res://scripts/config.gd").load_cfg("events")["sickness"]
	var sim = _new_sim()
	sim.hz.level = "normal"
	sim.stock["food"] = 50.0
	sim.hz._sickness(1.0)
	check(sim.hz.hungry_t == 0.0, "fed: the hunger clock stays at zero")
	sim.stock["food"] = 0.0
	sim.hz._sickness(30.0)
	check(sim.hz.hungry_t >= 30.0, "empty stores: the hunger clock runs")
	var h0: float = sim.hz.hungry_t
	sim.stock["food"] = 50.0
	sim.hz._sickness(10.0)
	check(sim.hz.hungry_t < h0 and sim.hz.hungry_t > 0.0, "fed again, it eases back slowly (%.1f -> %.1f)" % [h0, sim.hz.hungry_t])
	# long hunger: the director can't hold it back, and the hungriest falls ill first
	sim.time = 100.0 # (nobody falls ill at the very start: immunity runs to time 0)
	sim.director.on = true
	sim.director.tension = 999.0
	sim.stock["food"] = 0.0
	var weakest = sim.living()[3]
	for o in sim.living(): o.hunger = 60.0
	weakest.hunger = 2.0
	sim.hz.hungry_t = (float(cs["hungry_force_hours"]) + 2.0) * D.DAY_LEN / 24.0
	var tries := 0
	while weakest.sick <= 0 and tries < 60:
		sim.hz.sick_roll = 0.0
		sim.hz.spread_t = 99.0
		sim.hz._sickness(0.01)
		tries += 1
	check(weakest.sick > 0, "after %s hours of hunger the fever strikes the hungriest, director or not (%d rolls)" % [cs["hungry_force_hours"], tries])
	check(sim.living().filter(func(o): return o.sick > 0).size() == 1, "one falls ill at a time")
	# a fed camp under a full director: held back
	var fed = _new_sim()
	fed.hz.level = "normal"
	fed.director.on = true
	fed.director.tension = 999.0
	fed.stock["food"] = 200.0
	fed.time = 100.0
	for i in 60:
		fed.hz.sick_roll = 0.0
		fed.hz._sickness(0.01)
	check(fed.living().all(func(o): return o.sick <= 0), "a fed camp's sickness still waits for the director")

func test_policies() -> void:
	print("\n== The Council's policies (config/policies.json) ==")
	var sim = _new_sim()
	var P = sim.policy
	check(P.open_ids().size() == 7 and P.chosen["way_of_life"] == "mixed" and P.chosen["clans"] == "wary" and P.chosen["tribute"] == "custom", "seven policies, each with its default way (%s)" % str(P.summary()))
	check(P.effects().is_empty(), "the default ways change nothing: the base game")
	check(P.block("way_of_life", "tillers") != "", "Tillers need Farming first")
	check(P.set_choice("nonsense", "x") != "" and P.set_choice("forest", "nonsense") != "", "unknown policies and choices are refused")
	var mood0: float = sim.folk.mood
	var hunt0: float = sim.inv.mul("gather", "hunt/deer")
	check(P.set_choice("way_of_life", "hunters", "test") == "", "the Council decides: Hunters")
	check(sim.folk.mood < mood0 and P.pending.has("way_of_life") and P.chosen["way_of_life"] == "mixed", "it costs a little mood and takes time to take hold")
	check(P.block("way_of_life", "foragers") != "", "and can't be changed again right away")
	sim.time += D.DAY_LEN * 1.1
	P.update(0.1)
	check(P.chosen["way_of_life"] == "hunters" and sim.inv.mul("gather", "hunt/deer") > hunt0, "once it holds, hunting goes better (x%.2f)" % sim.inv.mul("gather", "hunt/deer"))
	# hunters go for deer first
	var deer = null
	for n in sim.nodes:
		if n.kind == "deer" and deer == null: deer = n
	var mid: Vector2 = deer.pos + Vector2(60, 0) # a deer and a bush equally far from here, nothing else near
	sim.nodes = sim.nodes.filter(func(n): return n == deer or n.res != "food" or n.pos.distance_to(mid) > 200)
	var bush = sim.add_node("bush", "food", mid + Vector2(60, 0), 30)
	var pick = sim.find_node("food", mid, -1, 150.0)
	check(pick == deer, "the hunters' way: gatherers seek deer before berries (picked %s)" % (pick.kind if pick else "nothing"))
	# the forest grows back faster when only dead wood is taken
	sim.time += D.DAY_LEN * 3
	P.set_choice("forest", "dead_wood")
	sim.time += D.DAY_LEN * 1.1
	P.update(0.1)
	check(is_equal_approx(sim.inv.mul("regrow"), 1.8) and sim.inv.mul("gather", "chop/tree") < 1.0, "dead wood only: the forest regrows x1.8, wood comes slower")
	# what to seek: insight on the chosen ideas grows faster
	var s2 = _new_sim()
	var u2 = s2.living()[0]
	s2.evo.practice(u2, "chop", 10.0)
	var plain: float = s2.evo.insight["tools"]
	var s3 = _new_sim()
	s3.policy.chosen["seek"] = "craft"
	s3.policy.rev += 1
	s3.evo.practice(s3.living()[0], "chop", 10.0)
	check(s3.evo.insight["tools"] > plain * 1.5, "seeking Craft: Polished Stone Tools comes faster (%.2f vs %.2f)" % [s3.evo.insight["tools"], plain])
	# the clans warm to a peaceful tribe
	var s4 = _new_sim()
	var s5 = _new_sim()
	s5.policy.chosen["clans"] = "peace"
	s5.policy.rev += 1
	for i in 2000:
		s4.rivals.update(0.5)
		s5.rivals.update(0.5)
	var cid: String = s4.rivals.clans.keys()[0]
	check(s5.rivals.clans[cid]["relation"] > s4.rivals.clans[cid]["relation"] + 3, "Peace first: the clans' feelings settle warmer (%.1f vs %.1f)" % [s5.rivals.clans[cid]["relation"], s4.rivals.clans[cid]["relation"]])
	# culture drifts with the ways, and a new way may run its on_start actions
	var s6 = _new_sim()
	s6.techs["fire"] = true
	var dev0: float = s6.devotion + 20.0
	s6.devotion = dev0
	s6.policy.set_choice("forest", "burn")
	s6.time += D.DAY_LEN * 1.1
	s6.policy.update(0.1)
	check(s6.devotion < dev0, "burning the forest troubles the spirits (devotion %.0f -> %.0f)" % [dev0, s6.devotion])
	var mart0: float = s6.evo.culture["martial"]
	s6.policy.chosen["clans"] = "warlike"
	s6.time += D.DAY_LEN
	s6.policy.update(0.1)
	check(s6.evo.culture["martial"] > mart0, "a warlike tribe grows more martial every day")
	# the Council: those who like and dislike it speak
	var talk: Array = s6.policy.council("hunt", "all")
	check(not talk.is_empty() and talk.all(func(t): return t["side"] in ["pro", "con"] and t["line"] != ""), "the elders speak for and against (%s)" % str(talk.map(func(t): return "%s:%s" % [t["who"].name, t["side"]])))
	var bel: Array = talk.filter(func(t): return "belligerent" in t["who"].traits)
	check(bel.all(func(t): return t["side"] == "pro"), "the belligerent want to hunt everything")
	check(not s6.policy.council_ctx("hunt", "all")["speakers"].is_empty(), "the LLM gets the speakers and their profiles")
	check("the_ways_the_tribe_lives_by" in s6.evo.world_ctx() and not s6.evo.world_ctx()["the_ways_the_tribe_lives_by"].is_empty(), "every persona knows the tribe's ways")
	# saved with the game
	var data: Dictionary = preload("res://scripts/save_game.gd").encode(sim)
	var s7 = _new_sim()
	preload("res://scripts/save_game.gd").decode_into(s7, data)
	check(s7.policy.chosen["way_of_life"] == "hunters" and s7.policy.chosen["forest"] == "dead_wood" and is_equal_approx(s7.inv.mul("regrow"), 1.8), "the ways are saved")

func test_leaders_and_the_ways() -> void:
	print("\n== Leaders push back on the tribe's ways ==")
	var sim = _new_sim()
	var devout = null
	for u in sim.living():
		if "devout" in u.traits and u.role == "": devout = u
	check(devout != null, "the tribe has a devout leader")
	if devout == null: return
	check(sim.policy.objection(devout, "settle").is_empty(), "under the default ways nobody objects")
	sim.techs["fire"] = true
	sim.policy.chosen["forest"] = "burn"
	sim.policy.rev += 1
	var ob: Dictionary = sim.policy.objection(devout, "settle")
	check(ob.get("policy", "") == "forest" and ob.get("wants", "") == "dead_wood", "a devout leader objects to burning the forest and wants dead wood only (%s)" % str(ob))
	check(sim.policy.objection(devout, "research").is_empty(), "but only for tasks the way touches")
	var ctx: Dictionary = sim.contracts.negotiation_ctx(devout, "Found a new settlement on the frontier", {}, false)
	check(not ctx["objection"].is_empty(), "the negotiation tells the persona")
	var r := Persona.propose(ctx)
	check(tr(sim.policy.choice_def("forest", "burn")["con"]) in r["speech"], "the offline persona voices it first (%s)" % r["speech"].left(120))
	# the ways stand: a sullen crew
	var san: Dictionary = sim.contracts.sanitize(r["blueprint"], {}, devout)
	var c = sim.contracts.create(san["blueprint"], devout, "x")
	var w0: float = sim.work_mul(devout)
	sim.policy.answer(devout, ob, false, c)
	check(c.flags.get("sullen", false) and sim.work_mul(devout) < w0, "if the ways stand, the crew works slower (%.2f -> %.2f)" % [w0, sim.work_mul(devout)])
	check(devout.memory.any(func(m): return "not heard" in m["text"]), "and the leader remembers")
	# heard: the way changes
	var s2 = _new_sim()
	var d2 = s2.unit_by_name(devout.name)
	s2.techs["fire"] = true
	s2.policy.chosen["forest"] = "burn"
	check(s2.policy.answer(d2, s2.policy.objection(d2, "settle"), true) == "" and s2.policy.pending.get("forest", {}).get("choice", "") == "dead_wood", "hearing them out changes the way (after a day)")
	check(d2.memory.any(func(m): return "was heard" in m["text"]), "and they remember being heard")
	# a war party under Peace first
	var s3 = _new_sim()
	s3.policy.chosen["clans"] = "peace"
	check(not s3.policy.warnings("war").is_empty() and s3.policy.warnings("settle").is_empty(), "the negotiation warns of war under Peace first")
	for id in ["ochre", "heron"]: s3.rivals.clans[id]["met"] = true
	s3.rivals.pending.clear()
	var wl = s3.unit_by_name("Alie")
	var wterms := {"kind": "war", "target": "heron", "objective": "loot", "crew_size": 4}
	var wctx: Dictionary = s3.contracts.negotiation_ctx(wl, "Raid", wterms, true, "", {}, [], "war")
	var wsan: Dictionary = s3.contracts.sanitize(Persona.propose(wctx)["blueprint"], wterms, wl)
	var mood0: float = s3.folk.mood
	var rel0: float = s3.rivals.clans[wsan["blueprint"]["target"]]["relation"]
	s3.contracts.create(wsan["blueprint"], wl, "Raid")
	check(s3.folk.mood < mood0 and s3.rivals.clans[wsan["blueprint"]["target"]]["relation"] < rel0, "a war party under Peace first troubles the tribe and the clan remembers")

func test_crisis() -> void:
	print("\n== Emergency mode (config/emergency.json) ==")
	var sim = _new_sim()
	var K = sim.crisis
	K.on = true
	for p in sim.predators: p.fled = true
	var v = sim.unit_by_name("Tuo")
	v.pos = D.VILLAGE + Vector2(160, 60)
	sim.assign_gather(v, "wood")
	var job0: Dictionary = v.job.duplicate()
	var tiger = sim.spawn_predator(v.pos + Vector2(30, 0), v.pos)
	v.last_hit_t = sim.time
	v.attacker_id = tiger.id
	K.update(0.05)
	check(K.active() and v in K.people() and K.title() != "", "a beast striking one of ours starts a crisis (%s, %d people)" % [K.title(), K.people().size()])
	check(K.slow() < 1.0, "and time slows (x%.2f)" % K.slow())
	check(K.order_block("torches") != "", "torches need fire first")
	check(K.order("fight") == "" and v.job.get("type", "") == "attack" and v.job.get("crisis", false) and v.resume_job.get("type", "") == job0["type"], "Fight!: they go for the beast, and their work waits")
	var d0: float = sim.unit_def(v)
	check(K.order("rally") == "" and not K.buff.is_empty(), "Rally to me")
	var best = null
	for u in K.people():
		if best == null or sim.unit_atk(u) > sim.unit_atk(best): best = u
	check(sim.crisis.def_bonus(best) > 0.0 and sim.unit_def(best) > sim.unit_def(best) - 0.01, "close to the rally point, everyone defends better (+%.0f)" % sim.crisis.def_bonus(best))
	sim.techs["fire"] = true
	sim.stock["wood"] = 50
	check(K.order("torches") == "" and tiger.fleeing and is_equal_approx(sim.stock["wood"], 44.0), "Torches!: the beast flees, for 6 wood")
	var s0: int = K.summary()["threats"]
	check(s0 == 0, "no threat left once it flees")
	check(K.order("torches") != "" and is_equal_approx(sim.stock["wood"], 44.0), "with nothing left to scare, torches are refused and cost nothing")
	check(K.order_block("fight") != "", "and with no threat there is nothing to fight")
	for u in K.people(): u.hp = u.max_hp
	check(K.order_block("wounded") != "", "nobody badly hurt: no one to tend")
	# it ends when all is quiet: everyone back to work, and they remember
	for i in 140: K.update(0.05)
	check(not K.active(), "when it is quiet, the crisis ends")
	check(v.memory.any(func(m): return "stood together" in m["text"]), "the people in it remember it")
	check(v.job.get("type", "") == job0["type"] and not v.job.get("crisis", false), "and go back to their work (%s)" % v.job.get("type", ""))
	# no new crisis right away
	var wolf = sim.spawn_predator(v.pos + Vector2(20, 0), v.pos)
	wolf.kind = "wolf"
	v.last_hit_t = sim.time
	v.attacker_id = wolf.id
	K.update(0.05)
	check(not K.active(), "a cooldown before the next one")
	sim.time += 60
	v.last_hit_t = sim.time
	K.update(0.05)
	check(K.active() and K.cur["kind"] == "wolf", "then wolves start one of their own")
	check(K.order("fall_back") == "" and K.people().all(func(u): return u.job.get("type", "") == "shelter"), "Fall back: everyone runs for the huts")
	K.end("handed")
	check(not K.active() and K.slow() == 1.0 and K.people().is_empty(), "the chieftain can hand it back")
	check(v.job.get("type", "") != "shelter", "and the people come out again")
	# taking command of a contract's crew
	var s2 = _new_sim()
	s2.crisis.on = true
	var crew: Array = s2.living().slice(0, 3)
	check(s2.crisis.start("contract", D.VILLAGE + Vector2(500, 0), crew, 7) and s2.crisis.people().size() == 3, "a contract's crew can be taken in hand")
	check(s2.crisis.order("ring_fire") == "" and crew.all(func(u): return u.job.get("hold", false)), "To the fire: they run to the bonfire and stay")
	check(s2.crisis.summary()["active"] and s2.crisis.summary()["people"].size() == 3, "a game master can read it")
	var data: Dictionary = preload("res://scripts/save_game.gd").encode(s2)
	var s3 = _new_sim()
	preload("res://scripts/save_game.gd").decode_into(s3, data)
	check(s3.crisis.active() and s3.crisis.cur["kind"] == "contract", "a crisis under way is saved")

func test_director() -> void:
	print("\n== The director paces the hardships (config/director.json) ==")
	var sim = _new_sim()
	var Dr = sim.director
	Dr.on = true
	check(not Dr.active() and Dr.allow("blizzard"), "with the challenges off it rests")
	sim.hz.level = "normal"
	check(Dr.active() and Dr.cap() == 3.0, "on Normal it allows up to 3 tension")
	Dr.note("blizzard")
	Dr.note("blizzard")
	check(is_equal_approx(Dr.tension, 1.5), "a blizzard counts once, however often it is reported")
	Dr.note("clan_raid")
	check(not Dr.allow("eruption") and not Dr.allow("lightning") and Dr.allow("rain"), "after a blizzard and a raid (3.0): no eruption, not even lightning; rain still may (%.1f)" % Dr.tension)
	Dr.note("death")
	Dr.note("death")
	check(is_equal_approx(Dr.tension, 6.0), "every death counts")
	var t0: float = Dr.tension
	Dr.update(D.DAY_LEN)
	check(is_equal_approx(Dr.tension, t0 - 1.6), "tension eases by 1.6 a day")
	# a held-back hardship waits: a tiger raid comes back later
	sim.time = D.DAY_LEN * 10
	sim.hz.raid_t = 0.0
	sim.hz._raids(0.1)
	check(is_equal_approx(sim.hz.raid_t, Dr.retry()), "a tiger raid is put off (retry in %ds)" % Dr.retry())
	var cid: String = sim.rivals.clans.keys()[0]
	var c: Dictionary = sim.rivals.clans[cid]
	c["relation"] = -80.0
	c["raid_t"] = 0.0
	var preds0: int = sim.predators.size()
	sim.rivals._raids(c, 0.1)
	check(sim.predators.size() == preds0 and is_equal_approx(c["raid_t"], Dr.retry()), "a clan raid too")
	Dr.tension = 0.0
	Dr.deaths.clear() # (and out of distress: the deaths above put the tribe under mercy's cap)
	Dr.distress = false
	c["raid_t"] = 0.0
	for o in sim.living(): o.pos = D.VILLAGE + Vector2(-900, 600) # (nobody home and the stores full: the raid pays, rivals.raid_plan)
	sim.stock["food"] = 300.0
	sim.rivals._raids(c, 0.1)
	check(sim.predators.size() > preds0 or "demand_" + cid in sim.rivals.pending, "once the tribe has breathed, it comes")
	check(Dr.tension > 0.0, "and counts")
	# harsh allows more
	Dr.deaths.clear()
	Dr.distress = false
	sim.hz.level = "harsh"
	check(Dr.cap() == 5.0, "Harsh allows up to 5")
	# mercy: a tribe going under gets a breath and a gift
	var s2 = _new_sim()
	s2.director.on = true
	s2.hz.level = "normal"
	s2.stock["food"] = 1.0
	s2.director.update(10.0)
	check(s2.director.distress and s2.director.cap() == 0.5, "with the food gone the tribe is in distress: hardly anything more may come")
	s2.director.tension = 0.0
	check(not s2.director.allow("earthquake") and s2.director.allow("lightning"), "even with no tension, a tribe in distress is spared heavy blows")
	check(s2.stock["food"] >= 20.0, "and a gift helps it through (food %d)" % s2.stock["food"])
	var f1: float = s2.stock["food"]
	s2.stock["food"] = 1.0
	s2.director.update(10.0)
	check(s2.stock["food"] < 2.0, "not every time: the next gift waits days")
	check(s2.director.summary()["distress"] and s2.director.summary().has("tension"), "a game master can read it")
	var data: Dictionary = preload("res://scripts/save_game.gd").encode(s2)
	var s3 = _new_sim()
	preload("res://scripts/save_game.gd").decode_into(s3, data)
	check(s3.director.mercy_ready == s2.director.mercy_ready, "the director's state is saved")

func test_names() -> void:
	print("\n== Names for the newborn (config/names.json) ==")
	var N = preload("res://scripts/names.gd")
	check(N.count() > 5000, "the parts make thousands of names (%d)" % N.count())
	var sim = _new_sim()
	var taken := {}
	for u in sim.units: taken[u.name] = true
	var made: Array = []
	for i in 400:
		var nm: String = N.pick(taken)
		taken[nm] = true
		made.append(nm)
	var uniq := {}
	for nm in made: uniq[nm] = true
	check(uniq.size() == 400 and not made.has("Nameless"), "400 newborns, 400 different names (%s...)" % ", ".join(made.slice(0, 6)))
	var Ncfg: Dictionary = preload("res://scripts/config.gd").load_cfg("names")
	var surnames: Array = Ncfg["surnames"].map(func(s): return s[0] + " ")
	var adjs: Array = Ncfg["adjectives"].map(func(a): return a[0] + " ")
	var clan: int = made.filter(func(n): return surnames.any(func(s): return n.begins_with(s))).size()
	var nature: int = made.filter(func(n): return adjs.any(func(a): return n.begins_with(a))).size()
	check(clan > 50 and nature > 150, "both nature names (%d) and clan names (%d)" % [nature, clan])
	I18N.setup("zh")
	var bad: Array = made.filter(func(n): return I18N.t(n) == n or I18N.t(n).length() != 2)
	check(bad.is_empty(), "every one has a two-character Chinese name (%s; bad: %s)" % [", ".join(made.slice(0, 6).map(func(n): return I18N.t(n))), ", ".join(bad.map(func(n): return "%s=%s" % [n, I18N.t(n)]))])
	I18N.setup("en")
	# when the culture's names run out, the tribe still names its children
	D.BIRTH_NAMES = []
	sim.FOOD_STORE_BASE = 100000 # (room to keep it)
	sim.stock["food"] = 500
	sim.birth_timer = 9999.0
	var n0: int = sim.units.size()
	for i in 3:
		sim.birth_timer = 9999.0
		sim._update_births(0.1)
	var kids: Array = sim.units.slice(n0)
	check(kids.size() >= 1 and kids.all(func(u): return u.name != "Nameless" and u.name != ""), "newborns get built names (%s)" % ", ".join(kids.map(func(u): return u.name)))
	D.BIRTH_NAMES = D.BASE_BIRTH_NAMES.duplicate()

func test_lands() -> void:
	print("\n== The kind of land (config/lands.json) ==")
	var Lands = preload("res://scripts/lands.gd")
	Scenarios.apply()
	check(D.LAND.get("id", "") == "parkland" and float(D.LAND["woods"]["follow"]) == 0.0, "The Ford is parkland, its woods as they always were")
	var trees := {}
	var deer := {}
	var lands := {}
	for land in ["steppe", "parkland", "woodland", "old_forest"]:
		MapGen.generate("standard", 3, 4242, land)
		seed(4242)
		var sim = _new_sim()
		trees[land] = sim.nodes.filter(func(n): return n.kind == "tree").size()
		deer[land] = sim.nodes.filter(func(n): return n.kind == "deer").size()
		lands[land] = D.LAND.duplicate(true)
	print("   trees: ", trees, "  deer: ", deer)
	check(trees["steppe"] < trees["parkland"] and trees["parkland"] < trees["woodland"] and trees["woodland"] < trees["old_forest"], "the steppe has the fewest trees, the old forest the most")
	check(deer["steppe"] > deer["parkland"] and deer["old_forest"] < deer["parkland"], "open land carries more deer, deep forest fewer")
	check(Lands.weather(lands["steppe"], "drought") > 1.0 and Lands.weather(lands["old_forest"], "drought") < 1.0 and Lands.weather(lands["parkland"], "drought") == 1.0, "a steppe has more droughts, a forest fewer")
	check(float(lands["steppe"]["moisture"]) < 0.35 and float(lands["old_forest"]["moisture"]) > 0.7, "and the grass follows: dry steppe, damp forest")
	# the same seed makes the same land; random picks vary between seeds
	var a: Dictionary = Lands.resolve("random", 123)
	var b: Dictionary = Lands.resolve("random", 123)
	check(a == b, "the same seed, the same land")
	var seen := {}
	for s in 60: seen[Lands.resolve("random", s)["id"]] = true
	check(seen.size() >= 3, "random maps get different lands (%s)" % str(seen.keys()))
	var base: float = Lands.cfg()["lands"]["woodland"]["woods"]["count"]
	var j: float = Lands.cfg()["jitter"]
	var counts: Array = range(30).map(func(s): return Lands.resolve("woodland", s)["woods"]["count"])
	check(counts.all(func(c): return c >= base * (1.0 - j) - 0.001 and c <= base * (1.0 + j) + 0.001) and counts.max() - counts.min() > base * j * 0.5, "a land's numbers vary a little from map to map, within its bounds")
	MapGen.generate("standard", 3, 4242, "steppe")
	var sim2 = _new_sim()
	check(sim2.evo.world_ctx().get("the_land", "").contains("Steppe"), "the personas know the land they live on")
	Scenarios.apply()

func test_bridges() -> void:
	print("\n== Bridges across the river (bridges.gd, config/bridges.json) ==")
	var sim = _new_sim()
	check(D.BRIDGES.is_empty(), "a new game has no bridges")
	# a spot on the river level with the village, far from the ford
	var c0: Vector2 = Vector2.INF
	for dy in [0.0, -300.0, 300.0, -600.0, 600.0]:
		var c: Vector2 = D.nearest_river_point(D.VILLAGE + Vector2(0, dy))
		if not D.bridge_crossing(c).is_empty() and D.FORDS.all(func(f): return f["p"].distance_to(c) > float(sim.bridges.C["gap"]) + 50.0):
			c0 = c
			break
	check(c0 != Vector2.INF, "the river has a reach far from the ford")
	var x: Dictionary = D.bridge_crossing(c0)
	var home_end: Vector2 = x["a"] if D.home_side(x["a"]) else x["b"]
	var far_end: Vector2 = x["b"] if home_end == x["a"] else x["a"]
	var from: Vector2 = home_end + (home_end - far_end).normalized() * 80.0
	var to: Vector2 = far_end + (far_end - home_end).normalized() * 80.0
	var before: float = D.route_len(from, to)
	sim.stock["wood"] = 500
	check(sim.can_place("bridge", c0 + Vector2(20, 10)) != "", "a bridge needs Road Making")
	sim.techs["tools"] = true
	sim.inv.discover("road_making", sim.living()[0])
	check(sim.can_place("bridge", c0 + Vector2(20, 10)) == "", "with it, a bridge can be laid across the river (snapped to it): %s" % sim.can_place("bridge", c0 + Vector2(20, 10)))
	check(sim.can_place("bridge", D.VILLAGE) != "", "but not on dry land away from it")
	check(sim.can_place("bridge", D.FORDS[0]["p"]) != "", "nor by the ford")
	var s = sim.place_structure("bridge", c0 + Vector2(20, 10))
	check(s != null and s.pos.distance_to(c0) < 30.0, "the site stands on the river")
	sim.bridges.update(0.0)
	check(D.BRIDGES.is_empty() and D.is_water(c0), "a bridge being built carries nobody yet")
	# the builders reach it from the bank and finish it
	var u = sim.living()[0]
	u.pos = from
	sim.assign_build(u, s)
	for i in 8000:
		sim.tick(0.05)
		if s.built: break
	check(s.built, "builders working from the bank finish the bridge")
	sim.bridges.update(0.0)
	check(D.BRIDGES.size() == 1 and not D.is_water(c0) and not D.wading(c0), "a bridge that stands is a crossing, dry-shod")
	var after: float = D.route_len(from, to)
	check(after < before * 0.6, "the walk across is much shorter by the bridge (%d vs %d paces round by the ford)" % [after, before])
	var path: Array = D.route(from, to)
	check(path.size() == 3 and path[0].distance_to(home_end) < 12.0, "the way leads over the bridge (%s; ends %s, %s)" % [str(path), str(home_end), str(far_end)])
	# across it at a walk, not a wade
	var w = sim.living()[1]
	w.pos = home_end
	w.path = [far_end]
	var steps := 0
	while not sim.step_move(w, 0.05, 40.0) and steps < 2000: steps += 1
	var wade_steps: int = ceili(home_end.distance_to(far_end) / (40.0 * 0.55 * 0.05))
	check(steps < wade_steps * 0.7, "the deck is walked at full speed (%d steps; wading would take ~%d)" % [steps, wade_steps])
	# in flood the bridge stays open; the ford does not
	sim.nat.flood_left = 30.0
	var fd: Vector2 = D.FORDS[0]["p"]
	var ford_from: Vector2 = D.FORDS[0]["a"] + (D.FORDS[0]["a"] - fd).normalized() * 40.0
	var ford_to: Vector2 = D.FORDS[0]["b"] + (D.FORDS[0]["b"] - fd).normalized() * 40.0
	var dry: Array = D.route(ford_from, ford_to, true)
	check(dry.any(func(q): return q.distance_to(home_end) < 12.0 or q.distance_to(far_end) < 12.0), "in flood the way goes round by the bridge, not through the ford (%s)" % str(dry))
	check(D.dry_way(from, to) and sim.weigh.trip(u, to, 0.0, "", from)["why"] != "flood", "a trip across by the bridge is no flood trip")
	sim.nat.flood_left = 0.0
	# guarding: a war band whose way crosses the bridge is met at the bridge's head
	var band := {"stage": to + (to - from).normalized() * 300.0, "members": []}
	var guards: Array = sim.living().slice(0, 3)
	for g in guards: g.pos = from
	var post = sim.war._passage_post(band, guards, from + (from - to).normalized() * 200.0)
	check(post != null and post["kind"] == "bridge", "the War Chief holds the bridge the band must cross (%s)" % str(post))
	if post != null:
		var head: Vector2 = post["pos"]
		check(not D.in_river(head) and D.same_side(head, from) and head.distance_to(home_end) < 40.0, "at its head on our bank, where the deck meets the land")
	var mouth: Vector2 = sim.war.ford_mouth(0, D.VILLAGE)
	var fa: Vector2 = D.FORDS[0]["a"]
	var fb: Vector2 = D.FORDS[0]["b"]
	if D.same_side(fb, D.VILLAGE): # (the band comes from across the ford)
		var tmp := fa
		fa = fb
		fb = tmp
	var fband := {"stage": fb + (fb - fa).normalized() * 600.0, "members": []}
	if D.same_side(fa, D.VILLAGE):
		for g in guards: g.pos = mouth + (mouth - D.FORDS[0]["p"]).normalized() * 120.0 # (near enough to get there first)
		var fpost = sim.war._passage_post(fband, guards, mouth + (mouth - D.FORDS[0]["p"]).normalized() * 250.0)
		check(fpost != null and fpost["kind"] == "ford" and fpost["pos"].distance_to(mouth) < 1.0, "and a ford in its mouth (%s)" % str(fpost))
	# and a gate the same way: the passage through our wall on the band's way, held just inside
	var ring: Array = sim.walls.ring("palisade", D.VILLAGE, 260.0, "village", true, true, 2)
	sim.buildings_changed()
	var gates: Array = ring.filter(func(o): return o.gate)
	check(not gates.is_empty(), "a walled village with gates")
	if not gates.is_empty():
		var g = gates[0]
		var gmid: Vector2 = (g.a + g.b) * 0.5
		var out_dir: Vector2 = (gmid - D.VILLAGE).normalized()
		var gband := {"stage": gmid + out_dir * 600.0, "members": [], "clan": sim.rivals.clans.keys()[0]}
		var target: Vector2 = gmid - out_dir * 120.0
		for gg in guards: gg.pos = target
		var ways: Array = sim.war.passages(gband["stage"], target, str(gband["clan"]))
		check(not ways.is_empty() and ways.back()["kind"] in ["gate", "wall"], "the band's way meets our wall (%s)" % str(ways.map(func(w): return w["kind"])))
		var gpost = sim.war._passage_post(gband, guards, target)
		check(gpost != null and gpost["kind"] in ["gate", "wall"] and sim.inside_wall(gpost["pos"]) and gpost["pos"].distance_to(ways.back()["end"]) < 40.0, "the War Chief holds it from just inside, as a ford or a bridge (%s)" % str(gpost))
		var wc: Dictionary = sim.war.C.duplicate(true)
		wc["defence"]["ground"]["passages"].erase(gpost["kind"] if gpost != null else "gate")
		var keep_c: Dictionary = sim.war.C
		sim.war.C = wc
		var none = sim.war._passage_post(gband, guards, target)
		check(none == null or none["kind"] != (gpost["kind"] if gpost != null else "gate"), "a kind of passage the config doesn't list is not held (%s)" % str(none))
		sim.war.C = keep_c
		g.built = false
		g.breached = true
		sim.buildings_changed()
		var bways: Array = sim.war.passages(gband["stage"], target, str(gband["clan"]))
		check(not bways.is_empty() and bways.back()["kind"] == "breach" and sim.war._passage_post(gband, guards, target) != null, "and a breach the same way (%s)" % str(bways.map(func(w): return w["kind"])))
	# the planner: a bridge is laid only where the walking it saves repays its cost
	var sim2 = _new_sim()
	check(D.BRIDGES.is_empty(), "a new game's map has no bridge of the last one")
	sim2.techs["tools"] = true
	sim2.inv.discover("road_making", sim2.living()[0])
	sim2.stock["wood"] = 500
	sim2.soc.public_purse = 1000.0
	sim2.reveal(c0, 500.0)
	sim2.time = D.DAY_LEN * 2.0
	var walk_across := func(n: int) -> void:
		for i in n:
			var ww = sim2.living()[i % sim2.living().size()]
			ww.pos = from
			sim2.set_dest(ww, to)
	walk_across.call(2)
	var cost: float = sim2.bridges.cost_secs()
	check(cost > float(sim2.place_cost("bridge")["work"]), "a bridge costs its work and the labour of its wood (%d hand-seconds)" % cost)
	check(sim2.bridges.best().is_empty() and sim2.soc.build_price({"structure": "bridge"}) == 0.0 and sim2.improve.order("bridge") != "", "a couple of crossings a day don't repay a bridge (%s)" % str(sim2.bridges.appraise(D.bridge_crossing(c0))))
	sim2.bridges._cache_best = {}
	walk_across.call(60)
	var best: Dictionary = sim2.bridges.best()
	check(not best.is_empty() and best["pos"].distance_to(c0) < 300.0 and best["payback_days"] <= float(sim2.bridges.C["payback_days"]), "many walking the long way round do: the best spot is where they cross (%s)" % str(best))
	check(sim2.soc.build_price({"structure": "bridge"}) > float(sim2.soc.S["build"]["min_price"]), "and the plan prices it by the labour it saves (%.3f)" % sim2.soc.build_price({"structure": "bridge"}))
	check(sim2.improve.order("bridge") == "" and sim2.structures.any(func(o): return o.type == "bridge"), "a game master's order lays it out there")
	check(sim2.bridges.summary()["best"].has("payback_days"), "summary() reads what it saves and costs for a game master")

func test_roads() -> void:
	print("\n== Trails and roads (config/roads.json) ==")
	var sim = _new_sim()
	var R = sim.roads
	check(R.level.size() == sim.wear.size() and R.summary()["cells"].is_empty(), "the land starts without roads")
	# feet make a trail
	var p: Vector2 = D.VILLAGE + Vector2(200, 0)
	var k: int = R.cell(p)
	sim.wear[k] = 0.7
	sim.wear_changed()
	R._t = 0.0
	R.update(0.1)
	check(R.level[k] == 1 and R.speed_at(p) > 1.0, "where people walk again and again, a trail appears (x%.2f speed)" % R.speed_at(p))
	var u = sim.living()[0]
	u.pos = p
	var on_trail: float = sim.unit_speed(u)
	u.pos = D.VILLAGE + Vector2(-600, 300)
	check(on_trail > sim.unit_speed(u), "and people walk faster on it")
	sim.wear[k] = 0.05
	for i in int(R.C["fade_days"] * D.DAY_LEN) + 5:
		R._t = 0.0
		R.update(0.1)
	check(R.level[k] == 0, "an abandoned trail fades back into grass")
	# roads must be learned
	check(R.build_block(2) != "" and R.lay(D.VILLAGE, D.VILLAGE + Vector2(300, 0), "packed") != "", "roads can't be built before Road Making")
	sim.techs["tools"] = true
	sim.inv.discover("road_making", u)
	check(R.build_block(2) == "" and R.build_block(3) != "", "Road Making allows packed-earth roads; stone needs bronze")
	# a trail makes the road cheaper
	var a: Vector2 = D.VILLAGE + Vector2(60, 200)
	var b: Vector2 = D.VILLAGE + Vector2(420, 200)
	var cells: Array = R.plan(a, b, 2)
	var full: Dictionary = R.cost(cells, 2)
	for c in cells.slice(0, cells.size() / 2): R.level[c] = 1
	sim.wear_changed()
	check(R.cost(cells, 2)["wood"] < full["wood"], "over a trail a road costs less (%d vs %d wood)" % [R.cost(cells, 2)["wood"], full["wood"]])
	sim.stock["wood"] = 200
	var w0: float = sim.stock["wood"]
	var workers: Array = sim.living().filter(func(x): return x.role == "").slice(0, 3)
	check(R.lay(a, b, "packed", workers) == "" and sim.stock["wood"] < w0, "a packed-earth road is laid out and paid for")
	var rw = sim.structures.filter(func(s): return s.type == "roadworks")
	check(rw.size() == 1 and rw[0].cells.size() == cells.size() and workers.all(func(x): return x.job.get("struct_id", -1) == rw[0].id), "the workers set out to build it")
	_run(sim, 200)
	check(cells.all(func(c): return R.level[c] == 2) and not sim.structures.any(func(s): return s.type == "roadworks"), "they build it stretch by stretch, and the site is gone when it is done")
	u.pos = R.cell_pos(cells[2])
	check(R.speed_at(u.pos) >= 1.25, "on the road people walk a quarter faster")
	# the Steward makes the busiest trails a road
	var s2 = _new_sim()
	s2.time = D.DAY_LEN * 0.3
	s2.techs["tools"] = true
	s2.inv.discover("road_making", s2.living()[0])
	s2.stock["wood"] = 300
	for i in 20:
		var kk: int = s2.roads.cell(D.VILLAGE + Vector2(80 + i * 25, 120))
		s2.roads.level[kk] = 1
		s2.wear[kk] = 0.9
	s2.wear_changed()
	s2.appoint(s2.living()[0], "steward")
	var road_rule := {}
	for r in s2.improve.C["list"]:
		if r.has("road"): road_rule = r
	check(not s2.improve._road_cells(road_rule).is_empty(), "the Steward sees trails worth making a road")
	s2.improve._build(road_rule, "", "")
	check(s2.structures.any(func(s): return s.type == "roadworks"), "and has them made one")
	# saved with the game
	var data: Dictionary = preload("res://scripts/save_game.gd").encode(sim)
	var s3 = _new_sim()
	preload("res://scripts/save_game.gd").decode_into(s3, data)
	check(cells.all(func(c): return s3.roads.level[c] == 2), "roads are saved")

## People pick their way over worn ground (roads.way(), config/roads.json routing): a straight
## walk on open land, a bend to keep to a trail others wore, round a building, never across
## deep water; a fighter's dash stays straight.
func test_trail_routing() -> void:
	print("\n== Ways over worn ground (roads.way) ==")
	var sim = _new_sim()
	var R = sim.roads
	var a: Vector2 = sim.dry_spot(D.VILLAGE + Vector2(-700, -300))
	var b: Vector2 = sim.dry_spot(a + Vector2(0, 600))
	check(D.same_side(a, b), "the two ends are on one stretch of land")
	check(R.way(a, b) == [b], "on untouched ground the way is straight (%s)" % str(R.way(a, b)))
	check(R.way(a, a + Vector2(40, 0)) == [a + Vector2(40, 0)], "a few steps go straight")
	# a trail bending out to one side
	var m: Vector2 = (a + b) * 0.5 + Vector2(150, 0)
	for leg in [[a, m], [m, b]]:
		for i in 41:
			sim.wear[R.cell((leg[0] as Vector2).lerp(leg[1], i / 40.0))] = 1.0
	sim.wear_changed()
	R._t = 0.0
	R.update(1.0)
	sim.time += 20.0 # (past the kept ways)
	var w: Array = R.way(a, b)
	var near_m := w.any(func(q): return (q as Vector2).distance_to(m) < 60.0)
	check(near_m and w.back() == b, "a walker bends out to keep to the worn trail (%s, the bend at %s)" % [str(w), str(m)])
	var on := 0
	var all := 0
	var p := a
	for q in w:
		for i in 20:
			all += 1
			if sim.wear[R.cell(p.lerp(q, i / 20.0))] >= 0.5: on += 1
		p = q
	check(on > all * 0.8, "and walks on it most of the way (%d of %d)" % [on, all])
	R.C = R.C.duplicate(true)
	R.C["routing"]["open"] = 1.05 # (worn ground barely better: not worth the detour)
	R.reweigh_all()
	check(R.way(a, b) == [b], "a trail that saves too little isn't worth the detour")
	# a building in the way
	var sim2 = _new_sim()
	var mid: Vector2 = (a + b) * 0.5
	var h = sim2.add_structure("longhouse", mid)
	sim2.complete_structure(h, null)
	var w2: Array = sim2.roads.way(a, b)
	var hit := false
	p = a
	for q in w2:
		for i in 30:
			if p.lerp(q, i / 30.0).distance_to(mid) < 20.0: hit = true
		p = q
	check(w2.size() > 1 and not hit, "walkers go round a building, not through it (%s)" % str(w2))
	var u = sim2.living()[0]
	u.pos = a
	sim2.set_dest(u, b)
	check(u.path.size() > 1 and u.path.back() == b, "set_dest walks the way round it")
	sim2.set_dest(u, b, false)
	check(u.path == [b], "a fighter's dash goes straight")
	# never across deep water
	var x: Vector2 = _by_river(-400, 70.0)
	var y: Vector2 = _by_river(400, 70.0)
	check(D.same_side(x, y), "two points on the near bank")
	if D.same_side(x, y):
		var w3: Array = sim2.roads.way(x, y)
		var wet := false
		p = x
		for q in w3:
			for i in 30:
				if D.in_river(p.lerp(q, i / 30.0)): wet = true
			p = q
		check(not wet, "a way along the bank stays out of the river (%s)" % str(w3))

func test_discovery_odds() -> void:
	print("\n== Discovery by chance, and search quests (config/discovery.json) ==")
	var sim = _new_sim()
	for p in sim.predators: p.fled = true
	var a = sim.living().filter(func(u): return u.role == "")[0]
	var b = sim.living().filter(func(u): return u.role == "")[1]
	a.skills["forage"]["lv"] = 0
	b.skills["forage"]["lv"] = 4
	for t in ["gluttonous", "lazy"]:
		a.traits.erase(t)
		b.traits.erase(t)
	sim.set_job(a, {})
	sim.set_job(b, {})
	check(sim.find_chance(b, "mushroom") > sim.find_chance(a, "mushroom") * 2.0, "a skilled forager notices new foods more readily (%.4f vs %.4f per second)" % [sim.find_chance(b, "mushroom"), sim.find_chance(a, "mushroom")])
	a.skills["craft"]["lv"] = 0
	check(sim.find_chance(a, "copper") < sim.find_chance(a, "mushroom"), "with no skill in either, ores are harder to notice than foods")
	var idle: float = sim.find_chance(a, "mushroom")
	sim.assign_seek(a, a.pos, 200.0, "food")
	check(sim.find_chance(a, "mushroom") > idle * 4.0, "someone searching for foods is far keener (x%.1f)" % (sim.find_chance(a, "mushroom") / idle))
	# passing by is no longer enough
	var mush = sim.nodes.filter(func(n): return n.kind == "mushroom")[0]
	sim.reveal(mush.pos, 200)
	sim.set_job(a, {})
	a.pos = mush.pos + Vector2(30, 0)
	for i in 20: sim.tick(0.05)
	check(not sim.knows_find("mushroom"), "a moment beside a find is not enough to notice it")
	# a search quest
	var s2 = _new_sim()
	for p in s2.predators: p.fled = true
	var ld = s2.unit_by_name("Panshi")
	var ctx: Dictionary = s2.contracts.negotiation_ctx(ld, "Find something new", {"kind": "seek", "group": "food", "crew_size": 2}, true, "", {}, [], "seek")
	check(not ctx["env"]["places_you_could_search"].is_empty(), "the leader is told where foods might be found (%s)" % ", ".join(ctx["env"]["places_you_could_search"].map(func(p): return p["place"])))
	var r := Persona.propose(ctx)
	check(r["blueprint"].get("kind", "") == "seek" and r["speech"] != "", "the leader proposes a search: %s" % r["speech"])
	var san: Dictionary = s2.contracts.sanitize(r["blueprint"], {"kind": "seek", "group": "food", "crew_size": 2}, ld)
	check(san["ok"] and san["blueprint"]["group"] == "food" and san["blueprint"]["steps"][0]["action"] == "seek", "the plan is checked: foods, a place, days")
	var junk: Dictionary = s2.contracts.sanitize({"group": "gold", "place": 99, "days": 40, "crew_size": 30}, {"kind": "seek"}, ld)
	check(junk["ok"] and junk["blueprint"]["group"] == "food" and junk["blueprint"]["days"] <= 3 and junk["blueprint"]["crew_size"] <= 4, "an LLM's wild plan is clamped")
	var c = s2.contracts.create(san["blueprint"], ld, "Find something new")
	check(c.kind == "seek" and c.site.distance_to(D.VILLAGE) > 100, "the crew sets out for %s" % san["blueprint"]["place_name"])
	var searching := false
	for i in 600:
		s2.tick(0.1)
		if s2.contracts.crew(c).any(func(u): return u.job.get("type", "") == "seek" and u.pos.distance_to(c.site) < 400): searching = true
		if searching: break
	check(searching, "and searches there, roaming the place")
	var crewman = s2.contracts.crew(c)[0]
	s2.discover_find("honey", crewman, crewman.pos)
	check("honey" in c.flags.get("found", []), "what they find is credited to the search")
	for i in 3000:
		s2.tick(0.1)
		if c.status == "done": break
	check(c.status == "done" and not s2.living().any(func(u): return u.role == "contract" and u.contract_id == c.id), "the search ends and the crew comes home")
	check(s2.log_lines.any(func(e): return "The search" in e["text"] and "Wild Honey" in e["text"]), "the chronicle tells what they found")
	# the tribe remembers where it searched: the next search goes somewhere fresh
	check(s2.contracts.searched.size() == 1 and "honey" in s2.contracts.searched[0]["found"], "the search is remembered (found %s)" % ", ".join(s2.contracts.searched[0]["found"]) if s2.contracts.searched.size() == 1 else "the search is remembered")
	var woods: Array = s2.contracts.seek_places("food").filter(func(p): return p["kind"] == "forest")
	check(not woods.is_empty(), "there are woods to search for foods")
	var combed: Vector2 = woods[0]["pos"] # (woods stay put; riverbanks and meadows move day by day)
	s2.contracts.searched.append({"group": "food", "pos": combed, "day": s2.day(), "found": [], "place": woods[0]["name"]})
	var ctx2: Dictionary = s2.contracts.negotiation_ctx(ld, "Find something new", {"kind": "seek", "group": "food", "crew_size": 2}, true, "", {}, [], "seek")
	var pl2: Array = ctx2["env"]["places_you_could_search"]
	var there: Array = pl2.filter(func(p): return not p["we_searched_here"].is_empty())
	var w2: Array = pl2.filter(func(p): return p["place"] == woods[0]["name"])
	check(w2.is_empty() or w2[0]["we_searched_here"]["found"] == [], "the combed woods are dropped from the list, or the leader is told nothing was found there")
	check(there.any(func(p): return "Wild Honey" in p["we_searched_here"]["found"]) or not pl2.any(func(p): return p["kind"] == "riverbank"), "and what an earlier search found")
	check(pl2.back()["we_searched_here"].size() > 0, "places combed lately come after the fresh ones")
	for arch in ["cautious", "warrior", "mystic", "agrarian"]:
		ctx2["arch"] = arch
		var bp2: Dictionary = Persona.propose(ctx2)["blueprint"]
		check(pl2[int(bp2["place"])]["we_searched_here"].is_empty(), "so a leader (%s) searches somewhere new (%s)" % [arch, pl2[int(bp2["place"])]["place"]])
	check(s2.contracts.last_search("ore", combed).is_empty(), "a search for foods doesn't count against ores")
	# the crew: the keenest eyes for what is sought go, and the leader is told who they are
	var sv: Dictionary = ctx2["env"]["searchers"]
	check(sv["you"]["name"] == tr(ld.name) and not sv["would_go_with_you_in_this_order"].is_empty(), "the leader is told who would search with them")
	var pool: Array = s2.contracts.crew_pool(ld)
	var herbalist = pool[0]
	var crafter = pool[1]
	for u in pool: u.skills["lore"]["lv"] = 0
	herbalist.skills["lore"]["lv"] = 2
	crafter.skills["craft"]["lv"] = 4
	var order: Array = s2.contracts.seek_crew(pool, "medicine")
	check(order[0] == herbalist and s2.find_eye(herbalist, "medicine") > s2.find_eye(crafter, "medicine"), "for healing plants, the one who knows lore goes first (eye %.2f)" % s2.find_eye(herbalist, "medicine"))
	var mc: Dictionary = s2.contracts.sanitize({"group": "medicine", "crew_size": 2}, {"kind": "seek", "group": "medicine"}, ld)
	var k2 = s2.contracts.create(mc["blueprint"], ld, "Find healing plants")
	check(k2.crew_ids.has(herbalist.id) and not k2.crew_ids.has(crafter.id), "and the search for healing plants takes them, not the best crafter")
	for rec in s2.contracts.searched: rec["day"] = s2.day() - 99
	check(s2.contracts.last_search("food", combed).is_empty(), "and after some days the place is worth trying again")

func test_routine_matters() -> void:
	print("\n== The Steward decides routine matters ==")
	var sim = _new_sim()
	sim.stock["food"] = 200
	var asked := []
	sim.event_fired.connect(func(id): asked.append(id))
	sim._fire_event("festival")
	check(asked == ["festival"] and sim.pending_event == "festival", "without a Steward, the festival is asked")
	sim.resolve_event("festival", 2)
	sim.paused = false # (the HUD unpauses after a choice)
	sim.appoint(sim.living()[0], "steward")
	asked.clear()
	var food0: float = sim.stock["food"]
	sim._fire_event("festival")
	check(asked.is_empty() and sim.pending_event == "" and not sim.paused, "with a Steward it is decided, not asked")
	check(sim.stock["food"] < food0 and sim.log_lines.any(func(e): return "routine matter" in e["text"]), "a small gathering, reported in the chronicle")
	sim.stock["food"] = 0
	sim._fire_event("festival")
	check(asked.is_empty() and sim.log_lines[0]["text"].contains("No festival"), "with no food to spare, no festival this time")
	sim.steward_routine = false
	sim._fire_event("festival")
	check(asked == ["festival"], "and the player can take routine matters back")
	sim.resolve_event("festival", 2)
	sim._fire_event("overpop")
	check(sim.pending_event == "overpop", "matters that are not routine are always asked")

## A sim with everyday life switched on (as in the game), at day part `f` of day 1.
func _life_sim(f: float):
	var sim = _new_sim()
	sim.life.on = true
	sim.crisis.on = true # (as in the game: emergency mode is on, but no crisis is under way)
	sim.life.setup()
	sim.time = D.DAY_LEN * f
	return sim

func test_life() -> void:
	print("\n== Everyday life: meals, idle acts, bonds, spirits, speech ==")
	var Life = preload("res://scripts/life.gd")
	var Rx = preload("res://scripts/reactions.gd")
	check(Life.problems(Life.new(null).C).is_empty() and Rx.problems(preload("res://scripts/config.gd").load_cfg("reactions")).is_empty(),
		"config/life.json and reactions.json use only known verbs and conditions (%s)" % str(Life.problems(Life.new(null).C)))
	# the first families each have a friend; children are kin to their parent's line
	var sim = _life_sim(0.2)
	var adults: Array = sim.living().filter(func(u): return u.role == "")
	check(adults.all(func(u): return not sim.life.friends_of(u).is_empty()), "every family starts with a friend")
	var a = adults[0]
	var kid = sim.folk.make_child("Testkid", a)
	sim.units.append(kid)
	check(sim.life.kin(kid, a) and sim.life.bond(kid, a) >= 40.0, "a child is a new family line, kin to its parent's")
	# a meal: work is put down, people eat in a ring at the fire, then go back to work
	sim = _life_sim(0.3)
	var u = sim.unit_by_name("Bai")
	u.pos = D.VILLAGE + Vector2(120, 60)
	u.hunger = 50.0
	sim.assign_gather(u, "wood")
	sim.stock["food"] = 100.0
	sim.time = D.DAY_LEN * 0.345 # (the midday meal)
	var food0: float = sim.stock["food"]
	for i in 40: sim.tick(0.05)
	check(u.job.get("type", "") == "meal" and u.resume_job.get("type", "") == "gather", "at mealtime the hungry put down their work and come to eat (%s)" % u.job.get("type", ""))
	for i in 400:
		sim.tick(0.05)
		if u.job.get("type", "") != "meal": break
	check(u.hunger > 70.0 and sim.stock["food"] < food0, "they eat their fill from the stores (hunger %d, food %.1f -> %.1f)" % [u.hunger, food0, sim.stock["food"]])
	check(u.job.get("type", "") == "gather", "then go back to work")
	u.hunger = 90.0
	food0 = sim.stock["food"]
	sim.life.eat(u)
	var sv: Dictionary = sim.RULES["survival"]
	var fill: float = float(sv["meal_fill_fire"] if sim.has_tech("fire") else sv["meal_fill"])
	check(is_equal_approx(food0 - sim.stock["food"], float(sv["meal"]) * 10.0 / fill) and is_equal_approx(u.hunger, 100.0),
		"a meal costs food in proportion to what is eaten (%.2f for the last 10)" % (food0 - sim.stock["food"]))
	# where a meal is eaten is one weighed rule for everyone: the fire's company is worth
	# `fire_bonus` seconds of walking, so whoever is near enough gathers there and the rest eat
	# where they are (a farmer in the field, a maker at work indoors)
	sim = _life_sim(0.3)
	sim.stock["food"] = 100.0
	var meals: Dictionary = sim.life.C["meals"]
	check(meals.has("fire_bonus") and meals.has("acts_here"), "where a meal is eaten is one number (fire_bonus), not a table per job")
	var rule: Dictionary = sim.life.C.duplicate(true)
	sim.life.C = rule
	rule["meals"]["fire_bonus"] = 0.0 # (no walk to the fire is worth it)
	var plot = sim.add_structure("farm_plot", sim.dry_spot(D.VILLAGE + Vector2(-380, 60)))
	sim.complete_structure(plot, null)
	var farmer = sim.unit_by_name("Yan")
	farmer.hunger = 20.0
	sim.assign_field(farmer, plot)
	for i in 300:
		sim.tick(0.05)
		if farmer.doing == "till": break
	var field_pos: Vector2 = farmer.pos
	farmer.meal_slot = -99 # (a meal may have come while they walked out)
	sim.time = D.DAY_LEN * 0.345 # (the midday meal)
	for i in 20: sim.tick(0.05)
	check(farmer.job.get("type", "") == "meal" and not farmer.job.has("face"), "a farmer too far from the fire eats where they work")
	check(farmer.job["to"].distance_to(field_pos) < 40.0 and not sim.in_hut(farmer), "at the field, without walking back to the fire")
	for i in 400:
		sim.tick(0.05)
		if farmer.job.get("type", "") != "meal": break
	check(farmer.job.get("type", "") == "field" and farmer.hunger > 70.0, "then back to the field, fed (%d)" % roundi(farmer.hunger))
	sim.techs["tools"] = true
	sim.stock["stone"] = 20.0
	sim.stock["wood"] = 20.0
	var maker = sim.living().filter(func(x): return x.role == "" and x != farmer)[0]
	maker.hunger = 20.0
	maker.meal_slot = -99 # (they were asked at this meal already, idle and not hungry)
	check(sim.soc.assign_craft(maker, "tools"), "a toolmaker is sent to the bench")
	for i in 400:
		sim.tick(0.05)
		if sim.in_hut(maker) and maker.job.get("type", "") == "craft": break
	var bench: int = maker.inside
	sim.time = D.DAY_LEN * 0.345
	maker.meal_slot = -99
	for i in 20: sim.tick(0.05)
	check(maker.job.get("type", "") == "meal" and maker.job.get("inside", -1) == bench and sim.in_hut(maker), "a maker at work indoors eats there: hidden, sheltered and warm")
	for i in 400:
		sim.tick(0.05)
		if maker.job.get("type", "") != "meal": break
	check(maker.job.get("type", "") == "craft" and sim.in_hut(maker) and maker.inside == bench, "then back to the work, still indoors")
	# make the company worth any walk and the same farmer goes to the fire
	rule["meals"]["fire_bonus"] = 1e9
	farmer.hunger = 20.0
	farmer.meal_slot = -99
	sim.time = D.DAY_LEN * 0.345
	for i in 20: sim.tick(0.05)
	check(farmer.job.get("type", "") == "meal" and farmer.job.has("face"), "when the fire's company is worth the walk, they gather round it")
	# but a crowd is no company: past `fire_crowd` at one fire the rest eat where they are
	sim = _life_sim(0.3)
	sim.stock["food"] = 100.0
	var crowd: Dictionary = sim.life.C.duplicate(true)
	sim.life.C = crowd
	crowd["meals"]["fire_bonus"] = 1e9 # (any walk is worth it: only the crowd keeps them away)
	crowd["meals"]["fire_crowd"] = 2
	for o in sim.living():
		o.pos = D.VILLAGE + Vector2(randf_range(-40, 40), randf_range(-40, 40))
		o.hunger = 20.0
		o.meal_slot = -99
		sim.set_job(o, {})
	sim.time = D.DAY_LEN * 0.345
	for i in 40: sim.tick(0.05)
	var eating: Array = sim.living().filter(func(o): return o.job.get("type", "") == "meal")
	var at_fire: Array = eating.filter(func(o): return o.job.has("face"))
	check(at_fire.size() == 2 and eating.size() > at_fire.size(), "a fire is good company for `fire_crowd` and no more (%d of %d went)" % [at_fire.size(), eating.size()])
	check(eating.size() - at_fire.size() >= 3, "the rest sit down where they are (%d)" % (eating.size() - at_fire.size()))
	# idle acts: nobody just stands about for long
	sim = _life_sim(0.2)
	u = sim.unit_by_name("Yan")
	sim.set_job(u, {})
	u.pos = D.VILLAGE + Vector2(40, 40)
	for i in 120: sim.tick(0.05)
	check(u.job.get("type", "") in ["life", "art", "ritual"], "someone with nothing to do finds something to do (%s, %s)" % [u.job.get("type", ""), u.act])
	# a chat: they meet, face each other, talk; the bond grows (or they quarrel)
	sim = _life_sim(0.2)
	var p1 = sim.unit_by_name("Bai")
	var p2 = sim.unit_by_name("Yan")
	for o in sim.living():
		o.pos = D.VILLAGE + Vector2(-900, 0) # (everyone else is out of reach)
	for o in [p1, p2]:
		sim.set_job(o, {})
		o.pos = D.VILLAGE + Vector2(60, 60)
	sim.life.set_bond(p1, p2, 10.0)
	var chat: Dictionary = sim.life.C["idle"]["acts"].filter(func(x): return x["id"] == "chat")[0]
	check(sim.life.start(p1, chat) and p2.job.get("with", -1) == p1.id, "two people idle near each other can sit down to talk")
	var spoke := false
	for i in 300:
		sim.tick(0.05)
		if p1.say_until > sim.time: spoke = true
		if p1.job.is_empty() or p1.job.get("type", "") != "life": break
	check(spoke and absf(sim.life.bond(p1, p2) - 10.0) >= 5.0, "they talk (speech marks) and the bond changes (%.0f)" % sim.life.bond(p1, p2))
	# an earthquake ends the talk at once: they run into the open, crying out
	sim.life.start(p1, chat)
	for i in 40: sim.tick(0.05)
	p1.say = "Saw deer tracks by the water."
	p1.say_until = sim.time + 3.0
	sim.nat.quake()
	sim.tick(0.05)
	var cries: Array = sim.life.C["talk"]["quake"]
	check(p1.job.get("type", "") == "cover" and p2.job.get("type", "") == "cover", "when the earth shakes, the talk stops: both run for the open")
	check(p1.say == "" or p1.say in cries, "and their idle words are cut off (now: '%s')" % p1.say)
	sim.set_job(p1, {})
	p1.idle_t = 99.0
	sim.life.idle(p1, 0.1)
	check(p1.job.is_empty(), "nobody starts a pastime while the ground shakes")
	# weariness: work tires, sleep restores, and the weary work slower
	sim = _life_sim(0.05)
	u = sim.unit_by_name("Bai")
	sim.assign_gather(u, "wood")
	for i in 400: sim.tick(0.05)
	check(u.fatigue > 10.0, "work makes people weary (%d)" % roundi(u.fatigue))
	var w0: float = sim.work_mul(u)
	u.fatigue = 100.0
	check(sim.work_mul(u) < w0 * 0.9 and sim.life.speed_mult(u) < 0.9, "the weary work and walk slower")
	u.sleeping = true
	sim.life._fatigue(u, 10.0)
	check(u.fatigue < 70.0, "and sleep restores them")
	# grief: a friend dies, the living grieve and their spirits fall
	sim = _life_sim(0.2)
	p1 = sim.unit_by_name("Bai")
	p2 = sim.unit_by_name("Yan")
	sim.life.set_bond(p1, p2, 70.0)
	var t0: float = sim.life.morale_target(p1)
	sim.kill_unit(p2, null)
	check(p1.grief > 10.0 and p1.mourn_id == p2.id and sim.life.morale_target(p1) < t0, "losing a friend brings grief (%.0f) and low spirits" % p1.grief)
	# friends come from further to help the hurt
	sim = _life_sim(0.2)
	var v = sim.unit_by_name("Yan")
	var fr = sim.unit_by_name("Bai")
	for o in sim.living():
		if o != v: o.pos = v.pos + Vector2(2000, 0) if o != fr else v.pos + Vector2(430, 0)
	fr.pos = sim.dry_spot(fr.pos)
	sim.life.set_bond(v, fr, 70.0)
	v.hp = v.max_hp * 0.5
	sim.react.trigger("hurt", {"victim": v, "at": v.pos})
	check(D.same_side(fr.pos, v.pos) and fr.job.get("type", "") == "aid", "a friend comes from further away to tend the wounded")
	# something to see: a finished building draws the idle
	sim = _life_sim(0.2)
	for o in sim.living():
		if o.role == "":
			sim.set_job(o, {})
			o.pos = D.VILLAGE + Vector2(randf_range(-60, 60), randf_range(-60, 60))
	var site = sim.add_structure("hut", D.VILLAGE + Vector2(150, 120))
	sim.complete_structure(site, null)
	check(sim.units.any(func(o): return o.job.get("type", "") == "look"), "a new building draws people to come and see")
	# speech: lines from config, a cap on how many speak at once, lines from a game master
	sim = _life_sim(0.2)
	var ppl: Array = sim.living()
	var n := 0
	for o in ppl:
		if sim.life.say(o, "chat"): n += 1
	check(n == mini(ppl.size(), int(sim.life.C["speech"]["max_shown"])), "at most a few speak at once (%d)" % n)
	check(sim.life.add_lines("nonsense", ["x"]).size() == 1 and sim.life.add_lines("chat", ["Hello there", 7, ""]).is_empty() and sim.life.extra_lines["chat"] == ["Hello there"],
		"a game master's new lines are checked (known situations, strings only)")
	# the story actions a game master can use
	sim = _life_sim(0.2)
	p1 = sim.unit_by_name("Bai")
	p2 = sim.unit_by_name("Yan")
	sim.life.set_bond(p1, p2, 0.0)
	sim.story.run([{"bond": 45, "who": "name:Bai", "with": "name:Yan"}, {"say": "The river is high.", "who": "name:Bai"}, {"morale": -30, "who": "name:Yan"}], null)
	check(p2 in sim.life.friends_of(p1) and p1.say == "The river is high." and p2.morale < sim.folk.mood - 20, "story actions set bonds, words and spirits")
	check(sim.story.people("$nobody", {}).is_empty(), "an unknown person var means nobody, never everyone")
	# a family in despair asks to leave; letting them go sends them away
	sim = _life_sim(0.2)
	u = sim.unit_by_name("Yan")
	u.morale = 5.0
	u.low_t = D.DAY_LEN * 2.0
	sim.folk.mood = 5.0
	sim.life.update(1.0)
	sim.tick(0.05)
	check(sim.pending_event == "discontent", "a family that stays in despair wants to leave: the chieftain is asked (%s)" % sim.pending_event)
	var d: Dictionary = sim.event_def("discontent")
	check(d["text"].contains("Yan") and d["options"].size() == 3, "the question names the family")
	var pop0: int = sim.living().size()
	sim.resolve_event("discontent", 2)
	sim.paused = false
	for i in 1000:
		sim.tick(0.05)
		if u.gone: break
	check(u.gone and u.dead and u.buried and sim.living().size() == pop0 - 1, "letting them go: the family walks away and is gone")
	check(not sim.story.holds({"deaths": 1}), "a family that left is not counted among the dead")
	# switched off: the old ways (tests)
	var off = _new_sim()
	u = off.unit_by_name("Bai")
	u.fatigue = 100.0
	check(off.life.work_mult(u) == 1.0 and off.life.speed_mult(u) == 1.0, "with everyday life off, nothing changes the old rules")

func test_spend() -> void:
	print("\n== Paying: all or nothing ==")
	var sim = _new_sim()
	sim.stock["wood"] = 10.0
	sim.stock["stone"] = 2.0
	check(not sim.spend({"wood": 5, "stone": 3}) and sim.stock["wood"] == 10.0 and sim.stock["stone"] == 2.0, "a price that can't be paid in full takes nothing")
	check(sim.spend({"wood": 5, "stone": 2}) and sim.stock["wood"] == 5.0 and sim.stock["stone"] == 0.0, "a price that can be paid is paid in full")
	sim.stock["lore"] = 0.0
	var food0: float = sim.stock["food"]
	var got: Dictionary = sim.give({"foodd": 10, "food": 5, "wood": "lots", "stone": NAN})
	check(got.keys() == ["food"] and sim.stock["food"] == food0 + 5 and not sim.stock.has("foodd"), "give ignores unknown resources and non-numbers (%s)" % str(got))
	sim.give({"food": -9999})
	check(sim.stock["food"] == 0.0, "taking more than there is leaves none, not a debt")
	check(not sim.spend({"foodd": 0}) and not sim.can_afford({"gold": 0}), "a price in an unknown resource can't be paid")
	sim.story.run([{"give": {"wodo": 50}}], {})
	check(sim.check_invariants().is_empty(), "a typo in a script's gift breaks nothing (%s)" % str(sim.check_invariants()))
	sim.stock["gold"] = 1.0
	check(sim.check_invariants().any(func(b): return "gold" in b), "the checker catches a resource that doesn't exist")
	sim.stock.erase("gold")
	# every price, gift and reward in the data names a real resource
	var unknown: Array = []
	var walk := func(f: Callable, v, where: String) -> void:
		if v is Dictionary:
			for k in v:
				if k in ["cost", "give", "reward", "get"] and v[k] is Dictionary:
					for r in v[k]:
						if not r in D.RESOURCES: unknown.append("%s.%s: %s" % [where, k, r])
				f.call(f, v[k], where + "." + str(k))
		elif v is Array:
			for i in v.size(): f.call(f, v[i], where)
	for f in DirAccess.get_files_at("res://config"):
		if f.ends_with(".json"): walk.call(walk, JSON.parse_string(FileAccess.get_file_as_string("res://config/" + f)), f)
	for lm in D.LANDMARKS: walk.call(walk, lm, "landmark " + str(lm.get("name", "")))
	check(unknown.is_empty(), "configs and landmarks name only real resources %s" % str(unknown))
	# every action and condition in the data has the right shape (story.run skips one that
	# doesn't, so a typo there would silently do nothing)
	var malformed: Array = []
	var Story = preload("res://scripts/story.gd")
	var walk2 := func(f: Callable, v, where: String) -> void:
		if v is Dictionary:
			for k in v:
				if k in ["do", "else_do", "on_start", "reward", "penalty"] and v[k] is Array:
					for act in v[k]:
						var bk: Array = Story.bad_keys(act, Story.ACTION_TYPES) if act is Dictionary else ["not an object"]
						if not bk.is_empty(): malformed.append("%s.%s: %s" % [where, k, str(bk)])
				elif k == "when" and v[k] is Dictionary and not Story.bad_keys(v[k], Story.COND_TYPES).is_empty():
					malformed.append("%s.when: %s" % [where, str(Story.bad_keys(v[k], Story.COND_TYPES))])
				f.call(f, v[k], where + "." + str(k))
		elif v is Array:
			for i in v.size(): f.call(f, v[i], where)
	for f in DirAccess.get_files_at("res://config"):
		if f.ends_with(".json") and f != "audio.json": walk2.call(walk2, JSON.parse_string(FileAccess.get_file_as_string("res://config/" + f)), f) # (audio's "when" has its own keys)
	for d in DirAccess.get_directories_at("res://cultures"):
		var cf := "res://cultures/%s/culture.json" % d
		if FileAccess.file_exists(cf): walk2.call(walk2, JSON.parse_string(FileAccess.get_file_as_string(cf)), d)
	walk2.call(walk2, {"script": D.SCRIPT}, "the_ford")
	check(malformed.is_empty(), "every action and condition in the configs, culture packs and scenario is well-formed %s" % str(malformed))
	check(sim.contracts.effect_text("ward").contains(str(int(sim.RULES["ward"]["cost"]["lore"]))), "the ward's text names its price from rules.json (%s)" % sim.contracts.effect_text("ward"))

func test_indexes() -> void:
	print("\n== Lookup tables follow the lists ==")
	var sim = _new_sim()
	var u = sim.units[-1]
	check(sim.unit_by_id(u.id) == u, "a person is found by id")
	var kid = sim.folk.make_child("Indexkid", u)
	sim.units.append(kid)
	check(sim.unit_by_id(kid.id) == kid, "and so is one added later")
	var stone: Array = sim.nodes_of("stone")
	var gone = stone[0]
	sim.nodes.erase(gone)
	var fresh = sim.add_node("boulder", "stone", gone.pos, 40)
	check(not gone in sim.nodes_of("stone") and fresh in sim.nodes_of("stone") and sim.node_by_id(gone.id) == null and sim.node_by_id(fresh.id) == fresh, "a node removed and another added: the tables follow")
	var swap = sim.folk.make_child("Swapkid", u)
	var list: Array = sim.units.duplicate()
	list[0] = swap
	sim.units = list # (as a loaded game swaps in its own lists: same size, other people)
	check(sim.unit_by_id(sim.units[0].id) == sim.units[0], "a new list of people (a loaded game) is indexed afresh")

func test_set_aside() -> void:
	print("\n== Work set aside comes back ==")
	var sim = _new_sim()
	var u = sim.living().filter(func(o): return o.role == "")[0]
	sim.assign_gather(u, "wood")
	var work: Dictionary = u.job
	sim.set_aside(u)
	sim.set_job(u, {"type": "meal", "to": u.pos, "face": u.pos, "t": 0.0, "eat": 5.0})
	sim.set_aside(u) # (then called to the oxen, or to carry a body, mid-meal)
	sim.set_job(u, {"type": "tend", "pen_id": -1, "t": 0.0})
	check(u.resume_job == work, "an errand on top of a meal on top of work: the work is what comes back")
	sim.end_errand(u)
	check(u.job == work and u.resume_job.is_empty(), "and it does")
	sim.set_job(u, {"type": "life", "act": "fire", "t": 0.0, "time": 5.0, "phase": 0})
	sim.set_aside(u)
	check(u.resume_job.is_empty(), "an idle act is not set aside")

func test_dispose() -> void:
	print("\n== An old game is freed ==")
	var n0 := Performance.get_monitor(Performance.OBJECT_COUNT)
	var sim = _new_sim()
	for i in 100: sim.tick(0.05)
	check(Performance.get_monitor(Performance.OBJECT_COUNT) > n0 + 100, "a game is many objects")
	sim.dispose()
	_sims.erase(sim) # (the suite's own list holds it too)
	sim = null
	var left := int(Performance.get_monitor(Performance.OBJECT_COUNT) - n0)
	check(left <= 0, "after dispose() nothing of it stays in memory (%d objects left)" % left)

## Counts the errors the engine reports (a script error doesn't throw: the function just
## stops), so a test can require that a call raised none.
class ErrorCount extends Logger:
	var n := 0
	var last := ""
	func _log_error(function: String, file: String, line: int, code: String, rationale: String, editor_notify: bool, error_type: int, script_backtraces: Array[ScriptBacktrace]) -> void:
		if error_type == ERROR_TYPE_WARNING: return
		n += 1
		if last == "": last = "%s:%d %s %s" % [file.get_file(), line, code, rationale]
	func _log_message(message: String, error: bool) -> void: pass

## What a game master (or a broken scenario, config or LLM reply) might send: wrong types,
## missing keys, huge, negative and non-numbers, nested junk.
const JUNK := [null, true, 0, -1, 1e12, -1e12, NAN, INF, "", "x", "food", [], [null, "a", {}], {}, {"a": {"b": [1]}}, Vector2(1e9, -1e9)]

func test_boundaries() -> void:
	print("\n== Junk at every entry point: no errors, no broken world ==")
	var errs := ErrorCount.new()
	OS.add_logger(errs)
	var sim = _new_sim()
	var u = sim.living()[0]
	var tried := {}
	var try := func(what: String, f: Callable) -> void:
		var before := errs.n
		f.call()
		if errs.n > before and not tried.has(what): tried[what] = errs.last
		errs.last = ""
	for j in JUNK:
		var js := str(j)
		for k in sim.story.ACTIONS: try.call("story.run %s" % k, func(): sim.story.run([{k: j}], null, {}))
		try.call("story.run junk list", func(): sim.story.run([j], null, {}))
		for k in ["contract", "time", "day", "pop", "flag", "found", "met_any", "met", "tech", "invention", "find", "era", "season", "built", "devotion", "mood", "food_frac", "homeless", "wood", "fewer", "deaths", "culture", "after", "told", "joined", "happened"]:
			try.call("story.holds %s" % k, func(): sim.story.holds({k: j}))
		try.call("dilemma_view", func(): sim.story.dilemma_view({"text": j, "options": j}))
		try.call("dilemma_choose", func(): sim.story.dilemma_choose({"text": j, "options": [{"label": j, "cost": j, "do": j}]}, 0))
		try.call("story.pose", func(): sim.story.pose(js, {"title": j, "text": j, "options": j}))
		try.call("contracts.sanitize", func(): sim.contracts.sanitize(j, {}, u))
		try.call("contracts.sanitize steps", func(): sim.contracts.sanitize({"kind": "settle", "steps": [j, {"action": j, "target_amount": j}], "crew_size": j, "abort_conditions": j}, {}, u))
		try.call("rivals.sanitize_terms", func(): sim.rivals.sanitize_terms(j, {"tribe_gives": {}, "clan_gives": {}}, ""))
		try.call("improve.order", func(): sim.improve.order(js))
		try.call("crisis.order", func(): sim.crisis.order(js))
		try.call("react.trigger", func(): sim.react.trigger(js, {}))
		try.call("react.trigger ctx", func(): sim.react.trigger("earthquake", {"at": j, "victim": j}))
		try.call("policy.set_choice", func(): sim.policy.set_choice(js, js))
		try.call("give", func(): sim.give({"food": j, js: j}))
		try.call("spend", func(): sim.spend({"food": j}))
		try.call("research", func(): sim.research(js))
		try.call("buildings", func():
			sim.upgrade(-1, js)
			sim.renovate_one(-1)
			sim.demolish(-1)
			sim.can_place(js if D.STRUCTURES.has(js) else "hut", Vector2(1e9, -1e9)))
	for i in 40: sim.tick(0.05)
	OS.remove_logger(errs)
	check(tried.is_empty(), "junk input raises no script error %s" % str(tried))
	var bad: Array = sim.check_invariants()
	check(bad.is_empty(), "and leaves the world sound %s" % str(bad))

func test_day_parts() -> void:
	print("\n== The parts of the day come from rules.json ==")
	var sim = _new_sim()
	var at := func(f: float) -> void: sim.time = D.DAY_LEN * (3.0 + f)
	at.call(0.5)
	check(not sim.rest_time() and not sim.is_day_part("dusk") and not sim.is_day_part("morning"), "midday is none of them")
	at.call(0.8)
	check(sim.rest_time() and sim.is_day_part("dark"), "night: rest and dark")
	at.call(0.99)
	check(sim.is_day_part("morning") and sim.is_day_part("dawn") and not sim.rest_time(), "a part can wrap past midnight")
	sim.RULES = sim.RULES.duplicate() # (RULES is the shared config: don't change it for the other tests)
	sim.RULES["day"] = sim.RULES["day"].duplicate()
	sim.RULES["day"]["night"] = [0.6, 0.9]
	at.call(0.65)
	check(sim.rest_time() and is_equal_approx(fmod(sim.night_start(), D.DAY_LEN), D.DAY_LEN * 0.6), "change the night in one place and bedtime follows")

## Rules about the code itself, checked by reading it: patterns that caused bugs before.
func test_source_rules() -> void:
	print("\n== Source rules ==")
	var rules := {
		"logic comparing the displayed activity (u.act is display text: read u.doing or the job)": RegEx.create_from_string("\\.act\\s*(==|!=)|\\.act\\.(begins_with|ends_with|contains)\\(|\\bin\\s+[a-z_]+\\.act\\b|match\\s+[a-z_.]*\\.act\\s*:"),
		"times of day compared by hand (use sim.is_day_part)": RegEx.create_from_string("day_frac\\(\\)\\s*[<>]=?\\s*0\\.\\d"),
		"calls to another module's private functions (make them public)": RegEx.create_from_string("\\bsim\\.(?:[a-z]+\\.)?_(?!cache)[a-z][a-z_]*\\("),
		"offices cleared by hand (use sim.vacate, which clears the title too)": RegEx.create_from_string("vice\\[\"(steward|warchief)\"\\]\\s*=[^=]"),
		"idle checked by hand (an idle act is idle too: use sim.is_idle or sim.spare_hand)": RegEx.create_from_string("^(?!.*func is_idle).*(get\\(\"type\", \"\"\\)\\s*(in\\s*\\[\"\"|==\\s*\"\"|!=\\s*\"\")|\\bjt\\s*(==|!=)\\s*\"\"|job\\.is_empty\\(\\) or [a-z_.]*job\\.get\\(\"type\", \"\"\\) == \"life\")"),
	}
	var bad_examples := ['if u.act == "Fighting":', 'x.act.begins_with("Dancing")', 'if "Idle" in u.act:', "if sim.day_frac() < 0.74:", "sim._end_errand(u)", "sim.react._start_aid(o)", 'u.job.get("type", "") in ["", "gather"]', 'if jt != "" and jt != "gather":', 'not (u.job.is_empty() or u.job.get("type", "") == "life")']
	for ex in bad_examples:
		check(rules.values().any(func(r): return r.search(ex) != null), "the source rules catch: %s" % ex)
	var hits := {}
	for f in DirAccess.get_files_at("res://scripts"):
		if not f.ends_with(".gd") or f == "lang_zh.gd": continue
		var lines := FileAccess.get_file_as_string("res://scripts/" + f).split("\n")
		for i in lines.size():
			var code: String = lines[i].split("#")[0] if not lines[i].strip_edges().begins_with("##") else ""
			for why in rules:
				if rules[why].search(code): hits[why] = hits.get(why, []) + ["%s:%d" % [f, i + 1]]
	for why in rules: check(not hits.has(why), "no %s %s" % [why, str(hits.get(why, []))])
	# The renderer's own rule: everything a villager's drawing reads off a person must be in their
	# picture's signature (_unit_sig), or a change to it is never redrawn (world_view.gd's header).
	var wvl := FileAccess.get_file_as_string("res://scripts/world_view.gd").split("\n")
	var fpos := {}
	for i in wvl.size():
		if wvl[i].begins_with("func "):
			var nm: String = wvl[i].substr(5)
			fpos[nm.left(nm.find("("))] = i
	var ure := RegEx.create_from_string("\\bu\\.([a-z_][a-z_0-9]*)")
	var fields_read := func(fname: String) -> Array:
		var i: int = fpos.get(fname, -1)
		if i < 0: return ["func %s not found" % fname]
		var j := i + 1
		while j < wvl.size() and not wvl[j].begins_with("func "): j += 1
		var out: Array = []
		for k in range(i, j):
			for m in ure.search_all(wvl[k].split("#")[0]):
				var fld := m.get_string(1)
				if not fld in out: out.append(fld)
		return out
	var probe := E.Unit.new()
	var ufields := {}
	for p in probe.get_property_list():
		if p["usage"] & PROPERTY_USAGE_SCRIPT_VARIABLE: ufields[p["name"]] = true
	var sig_fields: Array = fields_read.call("_unit_sig")
	var unseen: Array = (fields_read.call("_draw_unit") + fields_read.call("_draw_unit_sprite")).filter(
		func(fld): return ufields.has(fld) and not fld in sig_fields)
	check(unseen.is_empty(), "everything a villager's drawing reads off them is in their picture's signature (unseen: %s)" % [str(unseen)])

func test_unit_picture() -> void:
	print("\n== The villager's picture ==")
	var sim = _new_sim()
	var u = sim.living().filter(func(x): return not x.hero and not x.dead)[0]
	u.job = {} # (idle: a still person is redrawn only when their picture's signature changes)
	var WV = preload("res://scripts/world_view.gd")
	var wv = WV.new()
	wv.sim = sim
	wv._baked_men = true
	var key := "u%d" % u.id
	var sig := wv._unit_sig(u, key)
	check(sig >= 0, "an idle villager in the open has a picture")
	var old: Color = u.color
	u.color = Color(0.85, 0.2, 0.12, 1.0)
	check(wv._unit_sig(u, key) != sig, "a family's colour on their clothes redraws them (families.gd recolours in place)")
	u.color = old
	check(wv._unit_sig(u, key) == sig, "and their picture is what it was")
	wv.free()

func test_night_renovation() -> void:
	print("\n== Nobody renovates at night ==")
	var sim = _new_sim()
	for h in sim.structures.filter(func(s): return s.type == "hut" and sim.ours(s)): h.style = -1
	sim.evo.era = 2
	sim.stock["wood"] = 500.0
	sim.stock["stone"] = 500.0
	sim.time = D.DAY_LEN * 2.76 # (just after night falls)
	var u = sim.living().filter(func(o): return o.role == "")[0]
	check(sim.renovate([u]) == "" and sim.work_kind(u) == "renovate", "a renovation ordered at night (%s)" % sim.work_kind(u))
	for i in int(8 / 0.05): sim.tick(0.05)
	check(not sim.living().any(func(o): return sim.work_kind(o) == "renovate" and not o.sleeping and o.doing == "build"), "waits for the morning: nobody works on it in the dark")
	check(sim.work_kind(u) == "renovate", "the job is kept for the morning")
	sim.time = D.DAY_LEN * 3.05
	for i in int(20 / 0.05): sim.tick(0.05)
	check(u.doing == "build" or sim.structures.any(func(s): return s.style == 2), "and in the morning the work goes on")

func test_teardown() -> void:
	print("\n== A contract that ends lets its people go; the slain are not kept ==")
	var sim = _new_sim()
	var u = sim.unit_by_name("Panshi")
	var san: Dictionary = sim.contracts.sanitize(Persona.propose(sim.contracts.negotiation_ctx(u, "Found a new settlement on the frontier", {}, false))["blueprint"], {}, u)
	var c = sim.contracts.create(san["blueprint"], u, "Found a new settlement on the frontier")
	var hauling := func(): return sim.living().filter(func(o): return int(o.job.get("dropoff", -1)) == c.id or int(o.resume_job.get("dropoff", -1)) == c.id)
	var t := 0.0
	while t < 120 and (hauling.call().size() < 2 or not sim.contracts.is_running(c)):
		sim.paused = false
		sim.tick(0.05)
		t += 0.05
	var some: Array = hauling.call()
	check(some.size() >= 2, "the crew hauls wood to the contract (%d)" % some.size())
	some[0].resume_job = some[0].job.duplicate() # (as if set aside for a meal)
	sim.kill_unit(u, null)
	for i in int(2 / 0.05): sim.tick(0.05)
	check(c.status == "failed", "the contract fails when its leader falls (%s)" % c.status)
	check(hauling.call().is_empty(), "nobody keeps (or comes back to) work for the failed contract")
	var held: int = c.wood
	for i in int(30 / 0.05):
		sim.paused = false
		sim.tick(0.05)
	check(c.wood == held, "no more wood is lost into it (%d -> %d)" % [held, c.wood])
	check(sim.check_invariants().is_empty(), "no invariant broken (%s)" % str(sim.check_invariants()))
	var beast = sim.spawn_predator(D.VILLAGE + Vector2(900, 0))
	sim.damage_pred(beast, 9999.0, sim.living()[0], false)
	sim.tick(0.05)
	check(beast.dead and not beast in sim.predators, "a slain beast leaves the list")

func test_regrowth() -> void:
	print("\n== Every find that grows back does, the culture packs' too ==")
	var sim = _new_sim()
	var stuck: Array = []
	var n := 0
	for id in [""] + Cultures.ids():
		if id == "": Cultures.reset()
		else: Cultures.apply(id)
		var made: Array = []
		for k in D.FINDS:
			if float(D.FINDS[k]["regrow"]) <= 0.0 or (sim.hz.winter() and not D.FINDS[k]["winter"]): continue
			var nd = sim.add_node(k, D.FINDS[k]["res"], D.VILLAGE + Vector2(400 + made.size() * 3, 300), float(D.FINDS[k]["amount"]))
			nd.amount = 0.0
			made.append(nd)
		sim._cache_live_t = 0.0
		for i in 4: sim.tick(0.5)
		for nd in made:
			n += 1
			if nd.amount <= 0.0: stuck.append("%s:%s" % [id, nd.kind])
			sim.nodes.erase(nd)
	Cultures.reset()
	check(n > 80 and stuck.is_empty(), "%d emptied finds all grow back (stuck: %s)" % [n, ", ".join(stuck.slice(0, 8))])

func test_find_data() -> void:
	print("\n== What a find brings on discovery is its data ==")
	var sim = _new_sim()
	var u = sim.living()[0]
	var lore: float = sim.stock["lore"]
	sim.discover_find("willow", u, u.pos)
	check(is_equal_approx(sim.stock["lore"], lore + float(D.FINDS["willow"]["gives"]["lore"])), "willow bark gives its lore (%.0f -> %.0f)" % [lore, sim.stock["lore"]])
	var before: float = sim.evo.insight_frac("tools")
	sim.discover_find("flint", u, u.pos)
	check(sim.evo.insight_frac("tools") > before or sim.has_tech("tools"), "flint brings insight into tools (%.2f -> %.2f)" % [before, sim.evo.insight_frac("tools")])
	check(Cultures.validate({"id": "t", "name": "T", "desc": "d", "finds": [{"id": "f", "name": "F", "desc": "d", "gives": {"gold": 3}}]}).size() > 0, "a pack find that gives an unknown resource is refused")

## A band against a saber-tooth: it musters out of reach, charges together, rings the
## beast (flank blows hit harder) and lets its badly hurt fall back (config/hunt.json).
func test_carcass_rots() -> void:
	print("\n== A kill left out rots away ==")
	var sim = _new_sim()
	var g: Dictionary = sim.RULES["gathering"]
	var kill = sim.add_node("carcass", "food", sim.dry_spot(D.VILLAGE + Vector2(500, 300)), 35)
	kill.dead_t = sim.time
	kill.from_deer = true
	var deer0: int = sim.nodes.filter(func(n): return n.kind == "deer").size()
	for k in int(float(g["carcass_fresh"])) - 5:
		sim.time += 1.0
		sim._rot(kill, 1.0, false)
	check(kill.amount == 35.0 and kill in sim.nodes, "fresh for a day")
	var t := 0
	while kill in sim.nodes and t < 2000:
		sim.time += 1.0
		sim._rot(kill, 1.0, false)
		t += 1
	check(not kill in sim.nodes, "then it rots away and is gone (%d s later)" % t)
	check(sim.nodes.filter(func(n): return n.kind == "deer").size() > deer0, "and a deer taken still brings the herds back")
	var n1: int = sim.nodes.size()
	sim._rot(kill, 1.0, false)
	check(sim.nodes.size() == n1, "a rotted kill is gone once, not twice")
	var cold = sim.add_node("carcass", "food", sim.dry_spot(D.VILLAGE + Vector2(-500, 300)), 35)
	cold.dead_t = sim.time - float(g["carcass_fresh"]) - 1.0
	var warm = sim.add_node("carcass", "food", sim.dry_spot(D.VILLAGE + Vector2(-520, 340)), 35)
	warm.dead_t = cold.dead_t
	sim._rot(cold, 10.0, true)
	sim._rot(warm, 10.0, false)
	check(cold.amount > warm.amount, "the cold keeps meat longer (%.1f vs %.1f)" % [cold.amount, warm.amount])
	sim.dispose()

func test_worked_fields() -> void:
	print("\n== Worked fields: labour becomes food (the city plan, step 1) ==")
	var sim = _new_sim()
	for p in sim.predators: p.fled = true
	sim.research("farming")
	var plot = sim.add_structure("farm_plot", sim.dry_spot(D.VILLAGE + Vector2(-160, 140)))
	sim.complete_structure(plot, null)
	var hands: int = int(D.STRUCTURES["farm_plot"]["worked"]["hands"])
	var folk: Array = sim.living().filter(func(x): return x.role == "")
	check(sim.free_field(D.VILLAGE, 900.0) == plot, "a built field near home has free places")
	for i in hands: sim.assign_field(folk[i], plot)
	check(sim.field_hands(plot) == hands and sim.free_field(D.VILLAGE, 900.0) == null, "%d hands fill it; then it has no free place" % hands)
	for i in 400: sim.tick(0.05) # (walk there)
	check(folk[0].job.get("type", "") == "field" and folk[0].doing == "till", "they work it, hands busy tilling (%s)" % folk[0].act)
	var f0: float = sim.stock["food"]
	for k in 10: sim._do_field(folk[0], folk[0].job, 1.0)
	var got: float = sim.stock["food"] - f0
	var per: float = float(D.STRUCTURES["farm_plot"]["worked"]["food"]) * 10.0
	check(got > per * 0.6 and got < per * 2.0, "a hand at the field adds about its worked food (%.2f in 10 s, ~%.2f)" % [got, per])
	for i in hands: sim.set_job(folk[i], {})
	# nothing grows in winter: the field sends its hands away and no one is sent to it
	sim.hz.level = "normal"
	sim.time = D.DAY_LEN * sim.hz.SEASON_DAYS * 3 + 5.0
	check(sim.hz.winter() and not sim.field_yields(plot) and sim.free_field(D.VILLAGE, 900.0) == null, "no field work in winter")
	sim.assign_field(folk[0], plot)
	sim.lod_on = false # (one tick: everyone updates in it, whatever their id)
	sim.tick(0.05)
	sim.lod_on = true
	check(folk[0].job.get("type", "") != "field", "someone sent to a winter field is free again")
	sim.hz.level = "off"
	sim.time = D.DAY_LEN * 0.3
	# the Steward sends idle hands to the field when food runs short
	for u in folk: sim.set_job(u, {})
	sim.appoint(folk[-1], "steward")
	sim.stock["food"] = 0.0
	sim.vice_timer = 0.0
	sim._update_vice(0.05)
	check(sim.field_hands(plot) == hands, "short of food, the Steward fills the field first (%d)" % sim.field_hands(plot))
	# a farmer goes to the field by themselves
	sim.careers.on = true
	sim.set_job(folk[0], {})
	folk[0].career = "farmer"
	for i in range(1, hands): sim.set_job(folk[i], {})
	check(sim.careers.go_work(folk[0]) and folk[0].job.get("type", "") == "field", "a farmer's trade is the field (work_at)")
	var wc = folk[1]
	sim.set_job(wc, {})
	wc.career = "woodcutter"
	sim.stock["wood"] = 99999.0
	check(not sim.soc.trade_pays(wc), "a woodcutter's trade doesn't pay while the woodpile is high (the one rule)")
	_only_wood_wanted(sim)
	check(sim.soc.trade_pays(wc) and sim.careers.go_work(wc) and wc.job.get("res", "") == "wood", "but does, and they go chopping, when wood is what is wanted")
	wc.career = ""
	check(sim.careers.def("builder")["max"] is Dictionary and sim.story.count({"base": 3, "per_pop": 0.03}) == 3 + int(0.03 * sim.living().size()), "career places can grow with the tribe")
	# fewer than a count that grows with the tribe
	var n: int = sim.living().size()
	check(sim.story.holds({"fewer": {"farm_plot": {"per_pop": 2.0 / n}}}) and not sim.story.holds({"fewer": {"farm_plot": {"per_pop": 0.5 / n}}}), "fewer takes {per_pop}: 1 field is fewer than 2, not fewer than 0")
	check(not sim.story.holds({"fewer": {"farm_plot": {"per_pop": "lots"}}}) and sim.story.count({"bogus": 1}) == 0, "a malformed count holds nothing")
	# stores come from the buildings' `store`
	var c0: int = sim.food_cap()
	sim.research("pottery")
	var gr = sim.add_structure("granary", sim.dry_spot(D.VILLAGE + Vector2(160, 160)))
	sim.complete_structure(gr, null)
	check(sim.food_cap() == c0 + int(D.STRUCTURES["granary"]["store"]), "a granary adds its store (%d -> %d)" % [c0, sim.food_cap()])
	# a town's winter: from the second age the Steward raises warehouses, five granaries' worth each
	sim.stock["lore"] = 999.0
	for tk in ["fire", "pottery"]: sim.research(tk) # (pottery needs fire first)
	sim.evo.era = 2
	while sim.living().size() < 70: sim.folk.add_family(6)
	sim.stock["wood"] = 500.0
	sim.stock["stone"] = 50.0
	var wanted: Array = sim.improve.wanted().map(func(r): return r["structure"])
	check("warehouse" in wanted and wanted.find("warehouse") < wanted.rfind("granary") if wanted.has("granary") else "warehouse" in wanted, "short of a winter's stores in a town, a warehouse is wanted before more granaries (%s)" % str(wanted))
	var c1: int = sim.food_cap()
	var wh = sim.add_structure("warehouse", sim.dry_spot(D.VILLAGE + Vector2(-200, 260)))
	sim.complete_structure(wh, null)
	check(sim.food_cap() == c1 + 500, "a warehouse keeps 500 more")
	sim.evo.era = 1
	# a contract may build a longhouse once the second age has come; before that, a large hut
	var ld = folk[1]
	var bp := {"steps": [{"action": "build", "structure": "longhouse", "count": 1}]}
	var san: Dictionary = sim.contracts.sanitize(bp, {"kind": "settle"}, ld)["blueprint"]
	check(san["steps"].any(func(st): return st.get("structure", "") == "large_hut"), "in the first age a longhouse becomes a large hut")
	sim.evo.era = 2
	san = sim.contracts.sanitize(bp, {"kind": "settle"}, ld)["blueprint"]
	check(san["steps"].any(func(st): return st.get("structure", "") == "longhouse"), "in the second age a contract builds a longhouse")
	check(sim.check_invariants().is_empty(), "invariants hold: %s" % str(sim.check_invariants()))
	sim.dispose()

func test_need_rule() -> void:
	print("\n== The Steward's one rule: work goes where a hand is worth most (the society model's prices) ==")
	var sim = _new_sim()
	for p in sim.predators: p.fled = true
	sim.hz.level = "normal"
	sim.time = D.DAY_LEN * 0.3 # (spring)
	sim.stock["food"] = 0.0
	sim.stock["wood"] = 9999.0
	sim.stock["lore"] = 9999.0
	var nd: Dictionary = sim.steward_needs()
	check(is_equal_approx(nd["food"], 1.0) and nd["wood"] == 0.0 and nd["lore"] == 0.0, "no food: food is all the need (%s)" % str(nd))
	for k in 4: sim.add_structure("granary", sim.dry_spot(D.VILLAGE + Vector2(-300 + k * 60, 260)), true) # (room to store more than a camp's 80)
	sim.stock["food"] = 40.0
	var half: float = sim.steward_needs()["food"]
	sim.add_structure("granary", sim.dry_spot(D.VILLAGE + Vector2(-60, 320)), true)
	check(sim.steward_needs()["food"] > half, "food's target is full granaries: a new granary is more to fill (%.2f -> %.2f)" % [half, sim.steward_needs()["food"]])
	sim.steward_policy = "balanced"
	# the one rule's prices: the greatest need weighs most, the Council's way shifts them
	sim.stock["food"] = 0.0
	sim.stock["wood"] = 0.0
	var w: Dictionary = sim.soc.weights(false)
	check(float(w.get("food", 0.0)) > 0.0 and float(w.get("wood", 0.0)) > 0.0, "both short: both priced (%s)" % str(w))
	sim.steward_policy = "wood"
	var ww: Dictionary = sim.soc.weights(false)
	check(float(ww["wood"]) / float(ww["food"]) > float(w["wood"]) / float(w["food"]), "a wood-first Council prices wood higher against food (%.2f > %.2f)" % [float(ww["wood"]) / float(ww["food"]), float(w["wood"]) / float(w["food"])])
	sim.steward_policy = "balanced"
	# nothing needed of the stocks: none of them is priced; a building site still wants builders
	for r in ["food", "wood", "stone", "lore", "herbs", "copper", "tin"]: sim.stock[r] = 9999.0
	var wn: Dictionary = sim.soc.weights(false)
	check(["food", "wood", "stone", "lore"].all(func(r): return float(wn.get(r, 0.0)) <= 0.0), "with the stores full, no stock is priced (%s)" % str(wn))
	check(float(sim.soc.weights(true).get("build", 0.0)) > 0.0, "but a building site still wants builders")
	# a trade is worked while it pays its holder best
	sim.careers.on = true
	var wc = sim.living().filter(func(x): return x.role == "")[0]
	sim.set_job(wc, {})
	wc.career = "woodcutter"
	check(not sim.soc.trade_pays(wc), "a woodcutter's trade doesn't pay while the woodpile is high")
	_only_wood_wanted(sim)
	check(sim.soc.trade_pays(wc) and sim.careers.go_work(wc) and wc.job.get("res", "") == "wood", "and does when wood is what is wanted")
	wc.career = ""
	sim.dispose()

func test_shifts() -> void:
	print("\n== The Steward's work is a stint: then a new look at what is needed ==")
	var sim = _new_sim()
	for p in sim.predators: p.fled = true
	var st = sim.living().filter(func(x): return x.role == "")[0]
	sim.appoint(st, "steward")
	var u = sim.living().filter(func(x): return x.role == "" and x != st)[0]
	sim.time = D.DAY_LEN * 0.3
	for o in sim.living(): sim.set_job(o, {})
	sim.stock["food"] = 0.0
	sim.stock["wood"] = 9999.0 # (food is the one need)
	sim.stock["lore"] = 9999.0
	sim.vice_timer = 0.0
	sim._update_vice(0.05)
	check(u.job.get("type", "") == "gather" and u.job.has("shift_end"), "the Steward's gathering is a stint (%s)" % str(u.job.get("shift_end", "none")))
	sim.assign_gather(st, "wood")
	check(not st.job.has("shift_end"), "an order from the chieftain has no shift")
	u.job["shift_end"] = sim.time + 1.0
	u.carry_amt = 3
	u.carry_type = "food"
	var ended := false
	var hauled := false
	for k in 3000:
		sim.vice_timer = 999.0 # (the Steward waits: see that they come back idle)
		sim.tick(0.05)
		if u.carry_amt == 0: hauled = true
		if sim.is_idle(u):
			ended = true
			break
	check(ended and hauled, "past the stint they haul the load home and come back idle (hauled %s)" % str(hauled))
	sim.dispose()

func test_growth() -> void:
	print("\n== Growth: births by family lines, newcomers (the city plan, step 2) ==")
	var sim = _new_sim()
	for p in sim.predators: p.fled = true
	var hut_spots := 0
	for i in 12:
		var h = sim.add_structure("hut", sim.dry_spot(D.VILLAGE + Vector2(-260 + (i % 4) * 60, 200 + int(i / 4) * 60)))
		sim.complete_structure(h, null)
	sim.FOOD_STORE_BASE = 100000 # (room to keep it: food past the stores' room rots and secures nothing)
	sim.stock["food"] = 400.0
	var cb: Dictionary = sim.RULES["births"]
	var base := 1.0 / float(cb["every"])
	var r0: float = sim.birth_rate()
	var grown0: int = sim.living().filter(func(u): return u.role != "child").size()
	var paced: float = maxf(1.0, float(grown0) / float(cb["per_lines"])) * base
	check(r0 > 0.0 and r0 <= paced * 1.01, "a small band is born at its family lines' pace (%.4f/s, %d grown of %d a step)" % [r0, grown0, int(cb["per_lines"])])
	var nn: Array = sim.folk.add_family(6)
	check(nn.size() == 6 and nn.all(func(u): return u.role == "" and not u.dead and u.epithet == "Newcomer"), "folk.add_family brings grown families")
	sim.folk.add_family(20)
	var grown: int = sim.living().filter(func(u): return u.role != "child").size()
	var fill: float = float(sim.living().size()) / sim.pop_cap()
	var expect: float = maxf(1.0, float(grown) / float(cb["per_lines"])) * base * sim.crowd_taper(fill) * sim.soc.food_security()
	check(absf(sim.birth_rate() - expect) < 1e-6 and grown > int(cb["per_lines"]), "more family lines, more births (%d lines: %.4f/s)" % [grown, sim.birth_rate()])
	check(sim.crowd_taper(0.5) == 1.0 and sim.crowd_taper(0.9) < 0.5 and sim.crowd_taper(1.0) == 0.0, "births taper as the beds fill (%.2f at 90%%)" % sim.crowd_taper(0.9))
	check(sim.folk.summary().has("births_per_day"), "folk.summary() tells a game master the birth rate")
	var n0: int = sim.living().size()
	sim.story.run([{"newcomers": 2}], null)
	sim.story.run([{"newcomers": "lots"}, {"newcomers": -3}], null)
	check(sim.living().size() == n0 + 2, "the newcomers story action, junk ignored")
	# a vassal clan sends a family while we have beds to spare
	var cid: String = sim.rivals.clans.keys()[0]
	var cl: Dictionary = sim.rivals.clans[cid]
	cl["vassal"] = 3
	cl["pop"] = 12
	var got := false
	for k in 40:
		var before: int = sim.living().size()
		sim.folk._clan_families()
		if sim.living().size() > before:
			got = true
			break
	check(got and int(cl["pop"]) == 11, "a vassal clan's family moves to us (their people %d)" % int(cl["pop"]))
	# wanderers come to a thriving camp and ask to stay
	sim.life.on = true
	sim.folk.mood = 80.0
	sim.time = D.DAY_LEN * 3 + D.DAY_LEN * 0.15
	var asked := false
	for d in 60:
		sim.life.wander_day = -1
		sim.time = D.DAY_LEN * (3 + d) + D.DAY_LEN * 0.15
		if not sim.is_day_part("morning"): continue
		sim.life._wanderers(sim.living())
		if sim.life.pending == "wanderers":
			asked = true
			break
	check(asked and sim.life.wanderers >= 1, "wanderers ask to stay (%d)" % sim.life.wanderers)
	if asked:
		sim.life.pending = ""
		var w: int = sim.life.wanderers
		var n1: int = sim.living().size()
		var view: Dictionary = sim.event_def("wanderers")
		sim.resolve_event("wanderers", 0)
		check(view.get("options", []).size() == 3 and sim.living().size() == n1 + w, "welcomed, they join (%d)" % w)
	check(sim.check_invariants().is_empty(), "invariants hold: %s" % str(sim.check_invariants()))
	sim.dispose()

func test_tiers() -> void:
	print("\n== Settlements grow a tier and a name (the city plan, step 3) ==")
	var sim = _new_sim()
	for p in sim.predators: p.fled = true
	check("longhouse" in sim.SHELTERS and "granary" in sim.SHELTERS and not "bonfire" in sim.SHELTERS, "everything with beds shelters people, the longhouse too")
	check(sim.tier_of(D.VILLAGE) == "band", "the tribe starts as a band")
	check(sim.soc.level() == sim.tier_of(D.VILLAGE), "one ladder: the society model's level is the village's tier")
	check(sim.places_summary()[0]["binds"] != "" and sim.places_summary()[0]["level"] == "band", "places_summary() names the level and what binds there")
	var ps: Array = sim.places_summary()
	check(ps.size() == 1 and ps[0]["next"] != "" and not ps[0]["lacks"].is_empty(), "places_summary() says what the next tier lacks (%s)" % str(ps[0]["lacks"]))
	sim.research("farming")
	for i in 4:
		var h = sim.add_structure("large_hut", sim.dry_spot(D.VILLAGE + Vector2(-260 + i * 70, 220)))
		sim.complete_structure(h, null)
	var f = sim.add_structure("farm_plot", sim.dry_spot(D.VILLAGE + Vector2(200, 240)))
	sim.complete_structure(f, null)
	sim.folk.add_family(6)
	sim.folk.add_family(6)
	check(sim.tier_of(D.VILLAGE) == "band", "a field and beds don't make a village of a band: it is short of people (%s)" % str(sim.tier_lacks(D.VILLAGE, sim.tier_row("camp"))))
	for i in 3: sim.folk.add_family(6)
	var n0: int = sim.inv.feats.size()
	sim.tier_t = 0.0
	sim._tiers(0.05)
	check(sim.tier_of(D.VILLAGE) == "village", "with 35 people, beds and a field it is a village (%s)" % str(sim.tier_lacks(D.VILLAGE, sim.tier_row("village"))))
	check(sim.soc.level() == "village", "and the society model works at the village's level")
	check(sim.inv.feats.size() == n0 + 1 and sim.inv.feats[-1]["kind"] == "settlement", "rising a tier is an achievement")
	var nm: String = sim.settlement_name(D.VILLAGE)
	check(nm == sim.RULES["tiers"]["names"][0], "and the settlement takes a name (%s)" % nm)
	sim.tier_t = 0.0
	sim._tiers(0.05)
	check(sim.inv.feats.size() == n0 + 1, "once")
	check(sim.evo.world_ctx()["our_settlements"][0]["name"] == nm, "the personas hear of it by name")
	# careers in the personas' words stay short in a big tribe
	sim.careers.on = true
	var grown: Array = sim.living().filter(func(u): return u.role == "")
	for u in grown: u.career = "woodcutter"
	var words: Dictionary = sim.careers.in_words()
	check(words.size() == 1 and words.values()[0]["count"] == grown.size(), "past words_max holders, counts per trade (%s)" % str(words.keys()))
	for u in grown: u.career = ""
	# no new outpost while one of ours stands half empty
	var c = E.Contract.new()
	c.id = 9999
	c.kind = "settle"
	c.status = "done"
	c.site = sim.dry_spot(D.VILLAGE + Vector2(1400, 0))
	c.leader_id = grown[0].id
	sim.contracts.list.append(c)
	for i in 2:
		var h = sim.add_structure("hut", sim.dry_spot(c.site + Vector2(i * 50, 0)))
		sim.complete_structure(h, null)
	check(sim.contracts.settle_block() != "", "an outpost with empty beds holds back the next one (%s)" % sim.contracts.settle_block())
	var sealed: Dictionary = sim.contracts.seal(grown[1], "settle")
	check(not sealed["ok"], "so a settle contract can't be sealed")
	check(sim.story.holds({"can_settle": false}) and not sim.story.holds({"can_settle": true}), "can_settle tells the dilemmas so")
	var ns: int = sim.structures.size()
	sim.stock["wood"] = 200.0
	sim.story.run([{"lay_out": "hut"}], null)
	check(sim.structures.size() == ns + 1, "the lay_out action has a home laid out (grow the village)")
	# the director holds a raid back while a sickness wave is on
	sim.director.on = true
	sim.hz.level = "normal"
	sim.director.tension = 0.0
	check(sim.director.allow("clan_raid"), "a raid may come on a quiet day")
	for u in grown.slice(0, 3): u.sick = 1.0
	check(not sim.director.allow("clan_raid") and sim.director.stacking("clan_raid"), "not while three are sick")
	sim.hz.level = "off"
	check(sim.check_invariants().is_empty(), "invariants hold: %s" % str(sim.check_invariants()))
	sim.dispose()

func test_freezing() -> void:
	print("\n== Freezing, they head for the nearest warmth; fires need wood ==")
	var sim = _new_sim()
	for p in sim.predators: p.fled = true
	var u = sim.living().filter(func(x): return x.role == "")[0]
	var fire = sim.nearest_serving("warmth", D.VILLAGE)
	u.pos = sim.dry_spot(fire.pos + Vector2(-700, 300))
	u.hp = u.max_hp * 0.3
	sim.hz.level = "normal"
	sim.time = D.DAY_LEN * sim.hz.SEASON_DAYS * 3 + D.DAY_LEN * 0.4
	sim.hz.weather = "blizzard"
	check(sim.hz.cold_can_kill(), "a winter blizzard: the cold can kill")
	check(sim.react._start_warm({"below": 0.55, "until": 0.8}, u), "cold and hurt, they seek warmth")
	check(u.job.get("type", "") == "warm" and u.job["to"].distance_to(fire.pos) < 60.0, "at the nearest fire")
	# winter fuel: the fires burn wood, and without it they give no warmth
	var v = sim.living().filter(func(x): return x.role == "" and x != u)[0]
	v.pos = sim.dry_spot(fire.pos + Vector2(20, 20))
	sim.stock["wood"] = 50.0
	check(sim.fuel_rate() > 0.0 and sim.near_warmth(v), "in winter the fires burn wood (%.2f a second) and warm those beside them" % sim.fuel_rate())
	sim._burn_fuel(1.0)
	check(sim.stock["wood"] < 50.0, "the woodpile goes down")
	sim.stock["wood"] = 0.0
	check(sim.out_of_fuel() and not sim.near_warmth(v), "with no wood the fire is cold")
	sim.dispose()

func test_food_ledger() -> void:
	print("\n== The food ledger: every food in and out of the stores, by source (sim.food_summary) ==")
	var sim = _new_sim()
	sim.hz.level = "normal"
	sim.appoint(sim.living()[0], "steward")
	var start: float = sim.stock["food"]
	for i in 3000: sim.tick(0.1)
	var L: Dictionary = sim.food_summary()
	var fin := 0.0
	var fout := 0.0
	for k in L["in"]: fin += L["in"][k]
	for k in L["out"]: fout += L["out"][k]
	check(L["in"].keys().any(func(k): return str(k).begins_with("gather:") and k != "gather:?"), "gathered food is booked by the kind it came from (%s)" % str(L["in"].keys()))
	check(float(L["out"].get("eaten", 0.0)) > 0.0, "meals are booked as eaten")
	var drift: float = absf(start + fin - fout - sim.stock["food"])
	check(drift < 1.0, "the ledger balances: stock at start + in - out = stock now (off by %.2f)" % drift)

func test_society_alloc() -> void:
	print("\n== The Steward places hands by the society model (society.gd) ==")
	var sim = _new_sim()
	var short: Dictionary = sim.soc.weights(false)
	sim.stock["food"] = 0.0
	var hungry: Dictionary = sim.soc.weights(false)
	check(hungry.has("food") and hungry["food"] >= hungry.values().max(), "with the stores empty, food weighs most (%s)" % str(hungry))
	sim.stock["food"] = 5000.0
	var full: Dictionary = sim.soc.weights(false)
	check(float(full.get("food", 0.0)) < float(hungry["food"]) * 0.1, "with the stores full, food weighs little (%.3f against %.3f)" % [float(full.get("food", 0.0)), float(hungry["food"])])
	sim.stock["food"] = 0.0
	var u = sim.living().filter(func(x): return x.role == "")[0]
	var first: String = sim.soc.pick(u, false)
	var w1: float = sim.soc.weights(false)[first]
	check(first == "food" and w1 < float(hungry["food"]), "each hand placed is counted before the next: the next one gains less (%.3f < %.3f)" % [w1, float(hungry["food"])])
	for res in ["wood", "stone", "herbs", "lore"]: sim.stock[res] = 99999.0
	sim.stock["food"] = 99999.0
	var lv: Dictionary = sim.soc.S["levels"][sim.soc.level()]["hands"]
	check(sim.soc.weights(false).get("wood", 0.0) == 0.0, "a stock over its target gains nothing")
	check(not sim.soc.weights(false).has("build") and sim.soc.weights(true).has("build"), "building weighs only while a site waits")
	check(lv.has("comfort") and sim.soc.summary()["level"] in ["band", "camp", "village", "town", "city"], "the tribe's level reads the model's (%s)" % sim.soc.summary()["level"])
	# the one rule: each works where their hand is worth most; plenty is worth nothing, even to its masters
	sim.careers.on = true
	var wc = sim.living().filter(func(x): return x.role == "")[1]
	wc.career = "woodcutter"
	wc.skills["forage"]["lv"] = 8
	sim.stock["wood"] = 0.0
	sim.stock["food"] = 99999.0
	sim.soc._cache_explore = 1.0 # (the land in reach all seen)
	sim.soc._cache_explore_t = sim.time
	var w2: Dictionary = sim.soc.weights(false)
	check(sim.soc.best_for(wc, w2)[0] == "wood", "a woodcutter cuts wood while it is wanted")
	sim.stock["wood"] = 99999.0
	sim.stock["food"] = 0.0
	check(sim.soc.best_for(wc, sim.soc.weights(false))[0] == "food" and not sim.soc.trade_pays(wc), "with wood piled high and food short, the woodcutter goes for food, and doesn't go to the trees by themselves")
	# the designer's knobs: per challenge level, a step or a ramp of food security
	var S2: Dictionary = sim.soc.S.duplicate(true)
	S2["work"]["by_challenge"] = {"off": {"secure_from": 1.0, "secure_to": 1.4, "gather": {"food": 0.5}}}
	sim.soc.S = S2
	sim.hz.level = "off"
	check(float(sim.soc.work_val("secure_to")) == 1.4 and float(sim.soc.work_val("gather")["food"]) == 0.5 and float(sim.soc.work_val("reserve_days")) == float(S2["work"]["reserve_days"]), "a challenge level overrides only the knobs it names")
	sim.stock["food"] = 0.0
	sim.soc._cache_secure_t = -10.0
	check(sim.soc.food_security() == 0.0, "with empty stores and nobody on food, no food security")
	sim.hz.level = "normal"
	sim.soc.S = preload("res://scripts/config.gd").load_cfg("society")
	# no Steward: the idle choose their own work by the same rule
	for k in sim.vice: sim.vice[k] = -1
	var idler = sim.living().filter(func(x): return x.role == "" and x.career == "")[0]
	idler.job = {}
	idler.pos = idler.home
	sim.hz.level = "off"
	check(not sim.soc.self_work(idler), "an idle grown-up first waits a moment")
	sim.time += float(sim.soc.S["work"]["self_secs"]) + 1.0
	check(sim.soc.self_work(idler) and sim.soc.choice_of(idler.job) == "food", "then, with no Steward and food short, goes for food by themselves (%s)" % str(idler.job.get("type", "")))

func test_tools_indoors() -> void:
	print("\n== Tools wear and are made indoors, at home (society.gd goods) ==")
	var sim = _new_sim()
	sim.time = D.DAY_LEN * 0.3
	check(sim.soc.tool_mult("food") == 1.0 and not sim.soc.can_make("tools"), "without stone tools, no tools and no bonus")
	sim.techs["tools"] = true
	var adults: int = sim.living().filter(func(x): return x.role != "child").size()
	sim.stock["tools"] = float(adults)
	check(is_equal_approx(sim.soc.tool_mult("food"), 1.3) and is_equal_approx(sim.soc.tool_mult("wood"), 1.3) and sim.soc.tool_mult("lore") == 1.0, "a tool for every grown-up: food and wood work x1.3, the rites not")
	sim.stock["tools"] = 0.0
	sim.stock["stone"] = 10.0
	sim.stock["wood"] = 10.0
	var u = sim.living().filter(func(x): return x.role == "")[0]
	sim.evo.learn(u, "tools")
	check(sim.soc.assign_craft(u, "tools") and u.job["type"] == "craft", "someone is sent to make tools")
	var hut = sim.struct_by_id(u.job["struct_id"])
	for i in 400:
		sim.update_unit(u, 0.1)
		if sim.stock["tools"] >= 1.0: break
	check(sim.stock["tools"] >= 1.0 and sim.stock["stone"] == 9.0 and sim.stock["wood"] == 9.0, "a tool made pays its stone and wood (%.0f tools)" % sim.stock["tools"])
	check(u.inside == hut.id and sim.in_hut(u) and sim.near_warmth(u), "the maker works indoors: hidden, sheltered and warm")
	sim.set_job(u, {})
	sim.update_unit(u, 0.1)
	check(u.inside < 0 and not sim.in_hut(u), "and comes out when the work is done")
	sim.stock["tools"] = 5.0
	for x in sim.living().filter(func(y): return y.role == ""): sim.assign_gather(x, "food")
	for i in 30: sim.soc.tick(1.0)
	check(sim.stock["tools"] < 5.0, "tools wear with the hands that use them (%.2f left)" % sim.stock["tools"])
	sim.stock["tools"] = 0.0
	var w: Dictionary = sim.soc.weights(false)
	check(float(w.get("tools", 0.0)) > 0.0, "with hands at work and no tools, a toolmaker's day has a price (%.2f)" % float(w.get("tools", 0.0)))
	sim.stock["tools"] = float(adults) * 2.0
	check(float(sim.soc.weights(false).get("tools", 0.0)) == 0.0, "with tools enough for all, making more is worth nothing")
	# A pastime that is a chore of the house is done indoors too (life.json idle acts `inside`)
	var mender = sim.living().filter(func(x): return x.role == "" and not x.job.is_empty())[0]
	var act: Dictionary = sim.life.C["idle"]["acts"].filter(func(a): return a.get("id", "") == "mend")[0]
	check(act.get("inside", false), "mending tools is a chore done at home")
	check(sim.life.start(mender, act) and mender.job.has("inside"), "so the mender goes home to do it")
	for i in 200:
		sim.update_unit(mender, 0.1)
		if sim.in_hut(mender): break
	check(sim.in_hut(mender) and mender.inside == mender.job["inside"], "and mends indoors: hidden, sheltered and warm")
	var was = mender.inside
	while mender.inside >= 0 and mender.job.get("type", "") == "life": sim.update_unit(mender, 0.1) # (the chore runs its time out)
	check(was >= 0 and mender.inside < 0 and not sim.in_hut(mender), "and comes out when it is done")
	# A crafter sent from the bench to bed is no longer "inside" the hut on the way (or asleep by a fire)
	var maker = sim.living().filter(func(x): return x.role == "")[0]
	sim.stock["stone"] = 10.0
	sim.stock["wood"] = 10.0
	check(sim.soc.assign_craft(maker, "tools"), "a crafter is set to work again")
	maker.job["shift_end"] = sim.time + 1000.0 # (still at the bench when night comes)
	var mhut = sim.struct_by_id(maker.job["struct_id"])
	maker.pos = mhut.pos
	for i in 5: sim.update_unit(maker, 0.1)
	check(maker.inside == mhut.id, "the crafter works indoors")
	sim.time = D.DAY_LEN * 0.75
	for i in 30: sim.update_unit(maker, 0.1)
	check(maker.inside < 0, "when night takes them from the bench, they are no longer counted as inside (%d)" % maker.inside)

func test_civic_work_indoors() -> void:
	print("\n== Civic work uses configured indoor workplaces ==")
	var sim = _new_sim()
	sim.time = D.DAY_LEN * 0.3
	var ring = sim.add_structure("council_ring", D.VILLAGE + Vector2(100, 0), true)
	var temple = sim.add_structure("temple", D.VILLAGE + Vector2(120, 0), true)
	var clinic = sim.add_structure("healers_house", D.VILLAGE + Vector2(140, 0), true)
	var barracks = sim.add_structure("barracks", D.VILLAGE + Vector2(160, 0), true)
	var scribes = sim.add_structure("scribes_house", D.VILLAGE + Vector2(180, 0), true)
	var u = sim.living().filter(func(x): return x.role == "")[0]
	var jobs := [
		["order", ring.id, func(): sim.soc.assign_keep_order(u)],
		["ritual", temple.id, func(): sim.assign_ritual(u, D.VILLAGE + Vector2(400, 0))],
		["train", barracks.id, func(): sim.soc.assign_train(u)],
		["experiment", scribes.id, func(): sim.assign_experiment(u, D.VILLAGE + Vector2(400, 0), "test")]
	]
	for row in jobs:
		u.inside = -1
		u.pos = sim.struct_by_id(row[1]).pos
		row[2].call()
		check(int(u.job.get("indoor_id", -1)) == int(row[1]), "%s chooses its configured workplace" % row[0])
		sim.update_unit(u, 0.1)
		check(u.inside == int(row[1]) and sim.in_hut(u), "%s enters its configured workplace" % row[0])
		sim.set_job(u, {})
		u.inside = -1
	# Healing is a clinic service when a healer's house exists.
	var sick = sim.living().filter(func(x): return x != u and x.role == "")[0]
	sick.sick = 50.0
	sick.pos = clinic.pos + Vector2(40, 0)
	u.skills["lore"]["lv"] = 4
	check(sim.soc.assign_heal(u) and int(u.job.get("indoor_id", -1)) == clinic.id, "healing chooses the healer's house")
	u.pos = clinic.pos
	sim.update_unit(u, 0.1)
	check(u.inside == clinic.id and sick.tended_t > sim.time, "the healer works inside the clinic and tends the sick round it")
	# Nobody sick within reach of the clinic: the healer goes to the patient instead of healing from afar.
	sim.set_job(u, {})
	u.inside = -1
	sick.tended_t = -1.0
	sick.pos = clinic.pos + Vector2(900, 0)
	check(sim.soc.assign_heal(u) and not u.job.has("indoor_id"), "a patient out of the clinic's reach is visited where they lie")
	sim.update_unit(u, 0.1)
	check(sick.tended_t <= sim.time, "and is not tended from the clinic at a distance")
	# Art uses the person's own home when it is available.
	sim.set_job(u, {})
	u.inside = -1
	sim.folk.start_art(u)
	check(u.job.get("type", "") == "art" and u.job.has("indoor_id"), "art chooses a home as its configured workplace")

func test_walk_priced() -> void:
	print("\n== Walking costs time and food: the near work pays more (society.gd trip_share) ==")
	var sim = _new_sim()
	var folk: Array = sim.living().filter(func(x): return x.role == "")
	var a = folk[0]
	var b = folk[1]
	for x in [a, b]:
		x.home_id = -1
		x.skills["forage"]["lv"] = 3
		x.career = ""
	var tree = sim.find_node("wood", D.VILLAGE, D.region_at(D.VILLAGE), 900.0)
	a.home = tree.pos + Vector2(12, 0)
	b.home = D.VILLAGE
	var sa: Array = sim.soc.trip_spot(a, "wood")
	var sb: Array = sim.soc.trip_spot(b, "wood")
	check(not sa.is_empty() and not sb.is_empty() and float(sa[0][0]) < float(sb[0][0]), "the trees are nearer one home than the other (%s against %s)" % [str(sa), str(sb)])
	var ta: Array = sim.soc.trip_time(a, "wood")
	var tb: Array = sim.soc.trip_time(b, "wood")
	check(float(ta[0]) > float(tb[0]), "a shorter walk leaves more of a trip for the work (%.2f against %.2f)" % [float(ta[0]), float(tb[0])])
	check(float(tb[1]) < 1.0 and float(tb[1]) > 0.8, "the food a walk burns is counted: a little (%.3f)" % float(tb[1]))
	sim.soc.trip_avg["wood"] = (float(ta[0]) + float(tb[0])) * 0.5
	check(sim.soc.productivity(a, "wood") > sim.soc.productivity(b, "wood"), "the one living by the trees is worth more at wood (%.2f against %.2f)" % [sim.soc.productivity(a, "wood"), sim.soc.productivity(b, "wood")])
	check(sim.soc.trip_share(a, "wood") > 1.0 and sim.soc.trip_share(b, "wood") < 1.0, "against the mean trip of those at it: the nearer above, the farther below")
	check(sim.soc.trip_share(b, "tools") == 1.0 and sim.soc.trip_share(b, "rites") == 1.0, "work done at home or in the village walks nothing")
	var cfg: Dictionary = sim.soc.S.duplicate(true)
	cfg["work"]["trip"]["on"] = false
	sim.soc.S = cfg
	check(sim.soc.trip_share(b, "wood") == 1.0, "with the walk not priced, everyone's trip counts the same")

func test_store_room() -> void:
	print("\n== Food is planned against the stores' room (society.gd c_horizon, food_now_target) ==")
	var sim = _new_sim()
	var cap := float(sim.food_cap())
	var eat: float = sim.soc.food_demand(0)
	check(sim.soc.food_now_target(eat * 100.0) == cap, "today's window never asks for more than the stores hold (%.0f)" % cap)
	check(sim.soc.food_now_target(0.1) < cap, "and asks for less when the eating is small")
	var seasons: Array = [0, 0, 0, 0]
	var glut: Array = [eat * 4.0, 0.0, 0.0, 0.0] # (four days' food in one, then none)
	var even: Array = [eat, eat, eat, eat]
	var none: Array = [0.0, 0.0, 0.0, 0.0]
	sim.stock["food"] = 0.0
	var c_even: float = sim.soc.c_horizon(0.0, even, none, seasons)
	var c_glut: float = sim.soc.c_horizon(0.0, glut, none, seasons)
	check(c_even >= 0.99, "food that comes in as it is eaten covers the days (%.2f)" % c_even)
	if eat * 3.0 > cap:
		check(c_glut < c_even, "a glut past the stores' room rots: it does not carry the days after (%.2f against %.2f)" % [c_glut, c_even])
	sim.FOOD_STORE_BASE = 1000000
	var c_room: float = sim.soc.c_horizon(0.0, glut, none, seasons)
	check(c_room > c_glut, "with room to keep it, the same glut carries them further, less what spoils (%.2f)" % c_room)
	# a material's worth is its share of the labour in a piece, not the piece's whole worth
	sim.techs["hide"] = true
	sim.techs["farming"] = true
	var w: Dictionary = sim.soc.weights(false)
	var h: Dictionary = sim.soc.hands_now()
	var made: float = float(sim.soc.S["work"]["job_secs"]) / float(sim.soc.GOODS["cloth"]["work"])
	var piece: float = sim.soc.good_weight("cloth", w, h, true) / made
	var fw: float = sim.soc.input_weight("fibre", w, h)
	check(fw > 0.0 and fw < piece * sim.soc.rate_of("fibre") * 2.0, "fibre is worth a share of the cloth it makes (%.2f a hand against %.2f a piece)" % [fw, piece])

func test_healing_service() -> void:
	print("\n== Healing is a healer's work (society.gd heal) ==")
	var sim = _new_sim()
	sim.time = D.DAY_LEN * 0.3
	var folk: Array = sim.living().filter(func(x): return x.role == "")
	var sick = folk[0]
	var healer = folk[1]
	healer.skills["lore"]["lv"] = 4
	folk[2].skills["lore"]["lv"] = 0
	check(not sim.soc.weights(false).has("heal"), "nobody sick: no healing to do")
	sick.sick = 50.0
	var r0: float = sim.hz.heal_rate(sick, false)
	healer.pos = sick.pos + Vector2(10, 0)
	check(is_equal_approx(sim.hz.heal_rate(sick, false), r0), "a learned person merely standing near doesn't heal")
	var w: Dictionary = sim.soc.weights(false)
	check(float(w.get("heal", 0.0)) > 0.0, "someone sick: healing has a price (%.2f)" % float(w.get("heal", 0.0)))
	check(sim.soc.best_for(folk[2], {"heal": 99.0})[0] == "", "only those who know the healing are offered it")
	check(sim.soc.assign_heal(healer) and healer.job["type"] == "heal", "a healer is sent to the sick")
	if healer.job.has("indoor_id"): healer.pos = sim.struct_by_id(healer.job["indoor_id"]).pos # the clinic is the new workplace
	for i in 10: sim.update_unit(healer, 0.1)
	check(sim.time < sick.tended_t and sim.hz.heal_rate(sick, false) > r0 * 1.4, "and while tended the sick get well faster (%.4f against %.4f)" % [sim.hz.heal_rate(sick, false), r0])

func test_cloth() -> void:
	print("\n== Cloth from hides, worn against the cold (society.gd goods) ==")
	var sim = _new_sim()
	sim.time = D.DAY_LEN * 0.3
	var u = sim.living().filter(func(x): return x.role == "")[0]
	u.carry_kind = "carcass"
	sim.deposit(u, {"res": "food", "dropoff": -1}, 10)
	check(is_equal_approx(sim.stock["hides"], 10.0 * float(sim.RULES["gathering"]["hides_per_meat"])), "a butchered kill gives its hide with the meat (%.1f)" % sim.stock["hides"])
	check(sim.soc.cold_mult() == 1.0 and not sim.soc.can_make("cloth"), "without hide tailoring, no cloth")
	sim.techs["hide"] = true
	sim.stock["hides"] = 5.0
	sim.stock["fibre"] = 5.0
	var other = sim.living().filter(func(x): return x.role == "")[1]
	check(sim.soc.known_mult(other, "cloth") == float(sim.soc.S["work"]["known"]), "someone who doesn't know hide tailoring sews at half pace, while they learn")
	sim.evo.learn(u, "hide")
	check(sim.soc.known_mult(u, "cloth") == 1.0, "someone who knows it, at full")
	check(sim.soc.assign_craft(u, "cloth"), "someone is sent to sew clothes")
	for i in 400:
		sim.update_unit(u, 0.1)
		if sim.stock["cloth"] >= 1.0: break
	check(sim.stock["cloth"] >= 1.0 and sim.stock["fibre"] == 4.0 and sim.stock["hides"] == 5.0 and u.inside >= 0, "clothes are woven indoors from fibre, at home")
	var cold0: float = sim.hz.cold_rate_as(u, true, "clear")
	sim.stock["cloth"] = float(sim.living().size())
	check(sim.hz.cold_rate_as(u, true, "clear") <= cold0 and is_equal_approx(sim.soc.cold_mult(), float(sim.soc.GOODS["cloth"]["cold"])), "clothes for everyone, children too: the cold bites %.0f%% as hard" % (sim.soc.cold_mult() * 100.0))
	sim.stock["cloth"] = 0.0
	check(float(sim.soc.weights(false).get("cloth", 0.0)) > 0.0, "with nobody clothed, sewing has a price")
	# a tannery sews from hides (structures.json workshop.input), the good's own cost is fibre
	sim.set_job(u, {})
	u.inside = -1
	sim.stock["fibre"] = 0.0
	check(not sim.soc.assign_craft(u, "cloth"), "with no fibre and no tannery, no clothes are made")
	var tan = sim.add_structure("tannery", sim.dry_spot(u.home + Vector2(90, 40)), true)
	check(sim.soc.recipe("cloth", tan).keys() == ["hides"] and sim.soc.assign_craft(u, "cloth") and int(u.job.get("struct_id", -1)) == tan.id, "with hides in store, a tannery takes the maker")
	for i in 400:
		sim.update_unit(u, 0.1)
		if sim.stock["cloth"] >= 1.0: break
	check(sim.stock["cloth"] >= 1.0 and sim.stock["hides"] == 4.0, "and sews clothes there from a hide")
	# fibre is priced by the cloth it makes, and pulled as flax at the fields
	sim.stock["cloth"] = 0.0
	sim.stock["hides"] = 0.0
	sim.set_job(u, {})
	u.inside = -1
	check(float(sim.soc.weights(false).get("cloth", 0.0)) == 0.0, "with nothing to make it from, a maker's day makes nothing")
	sim.techs["farming"] = true
	check(float(sim.soc.weights(false).get("fibre", 0.0)) > 0.0, "but the fibre it wants has the price of the clothes it would make (%.3f)" % float(sim.soc.weights(false).get("fibre", 0.0)))
	var plot = sim.add_structure("farm_plot", sim.dry_spot(u.home + Vector2(-120, 60)), true)
	check(sim.set_to_work(u, "fibre", null, false) and u.job.get("crop", "") == "fibre" and int(u.job.get("struct_id", -1)) == plot.id, "someone is sent to pull flax at a field")
	for i in 300: sim.update_unit(u, 0.1)
	check(sim.stock["fibre"] > 0.0, "and the flax comes in as fibre (%.2f)" % sim.stock["fibre"])
	check(sim.soc.choice_of(u.job) == "fibre" and int(sim.soc.hands_now().get("fibre", 0)) >= 1, "they are counted at fibre, not at food")

func test_order() -> void:
	print("\n== Order: keepers against disputes (society.gd, model §6) ==")
	var sim = _new_sim()
	sim.time = D.DAY_LEN * 0.3
	check(sim.soc.order_mult() == 1.0 or sim.soc.order_demand_hands() <= 0.01, "a small band without a Steward needs no keeper of order")
	sim.appoint(sim.living()[0], "steward")
	sim.soc._cache_order_t = -10.0
	check(is_equal_approx(sim.soc.order_mult(), 1.0), "a camp's Steward keeps its order (coverage %.2f)" % sim.soc.order_coverage())
	for i in 32: sim.folk.add_family(6) # (most_at_once a call)
	sim.soc._cache_order_t = -10.0
	var m0: float = sim.soc.order_mult()
	check(m0 < 1.0 and sim.soc.order_coverage() < 0.5, "two hundred people and one Steward: disputes waste work (x%.3f, coverage %.2f)" % [m0, sim.soc.order_coverage()])
	check(float(sim.soc.weights(false).get("order", 0.0)) > 0.0, "keeping order has a price")
	var keepers: Array = sim.living().filter(func(x): return x.role == "").slice(1, 9)
	for k in keepers: sim.soc.assign_keep_order(k)
	sim.soc._cache_order_t = -10.0
	check(sim.soc.order_mult() > m0, "keepers at the fire settle them (x%.3f)" % sim.soc.order_mult())
	var no_inst: float = sim.soc.order_demand_hands()
	sim.techs["code"] = true
	check(sim.soc.order_demand_hands() < no_inst * 0.6, "the Tribal Code widens a keeper's span past the face-to-face limit (%.1f against %.1f hands)" % [sim.soc.order_demand_hands(), no_inst])

func test_standard() -> void:
	print("\n== Comfort and the standard of living (society.gd, model §10) ==")
	var sim = _new_sim()
	sim.time = D.DAY_LEN * 0.3
	sim.stock["goods"] = 0.0
	check(sim.soc.comfort_coverage() == 0.0 and float(sim.soc.weights(false).get("art", 0.0)) > 0.0, "with no daily goods, crafts have a price")
	sim.stock["goods"] = sim.soc.comfort_want() * 2.0
	check(sim.soc.comfort_coverage() == 1.0 and float(sim.soc.weights(false).get("art", 0.0)) == 0.0, "with goods enough, more crafts are worth nothing")
	var g0: float = sim.stock["goods"]
	for i in 30: sim.soc.tick(1.0)
	check(sim.stock["goods"] < g0, "daily goods are used up (%.2f of %.2f)" % [sim.stock["goods"], g0])
	sim.soc._cache_standard_t = -10.0
	var hi: float = sim.soc.standard()
	sim.stock["goods"] = 0.0
	sim.stock["food"] = 0.0
	sim.soc._cache_standard_t = -10.0
	var lo: float = sim.soc.standard()
	check(hi > lo and hi <= 1.0 and lo >= 0.0, "the standard falls with the stores and the goods (%.2f -> %.2f)" % [hi, lo])
	check(sim.soc.mood_term() < 0.0, "a low standard weighs on mood (%.1f)" % sim.soc.mood_term())

func test_safety_training() -> void:
	print("\n== Safety: the trained stand ready for the band a clan could send (society.gd) ==")
	var sim = _new_sim()
	sim.time = D.DAY_LEN * 0.3
	check(sim.rivals.expected_band().is_empty(), "the peaceful setting: no band to be ready for")
	sim.hz.level = "normal"
	var id: String = sim.rivals.clans.keys()[0]
	sim.rivals.clans[id]["relation"] = -60.0
	sim.rivals.clans[id]["warriors"] = 6
	var band: Array = sim.rivals.expected_band()
	check(band.size() >= 1 and band.size() == sim.rivals.band_size(sim.rivals.clans[id]), "a hostile clan: the band it would send now (%d)" % band.size())
	sim.rivals.clans[id]["strength"] = 6.0 # (a band far stronger than the tribe)
	sim.soc._cache_safety_t = -10.0
	check(sim.soc.safety_coverage() < 1.0 and float(sim.soc.weights(false).get("train", 0.0)) > 0.0, "a band stronger than the tribe stands: training has a price (coverage %.2f)" % sim.soc.safety_coverage())
	sim.rivals.clans[id]["strength"] = 0.1
	sim.soc._cache_safety_t = -10.0
	check(sim.soc.safety_coverage() == 1.0 and not sim.soc.weights(false).has("train"), "a weak band the tribe can meet as it is: no need to train")
	var u = sim.living().filter(func(x): return x.role == "")[0]
	sim.soc.assign_train(u)
	var wid: String = str(sim.arms.wielded(u).get("id", ""))
	var xp0: float = float(u.arms.get(wid, {}).get("xp", 0.0)) + 100.0 * float(u.arms.get(wid, {}).get("lv", 0))
	for i in 200: sim.update_unit(u, 0.1)
	var xp1: float = float(u.arms.get(wid, {}).get("xp", 0.0)) + 100.0 * float(u.arms.get(wid, {}).get("lv", 0))
	check(u.job.get("type", "") == "train" and xp1 > xp0, "training raises their mastery of the weapon they wield (%.1f -> %.1f)" % [xp0, xp1])

func test_build_price() -> void:
	print("\n== The plan builds for the need least covered (society.gd build_price) ==")
	var sim = _new_sim()
	var hut := {"structure": "hut"}
	var granary := {"structure": "granary"}
	var p0: float = sim.soc.build_price(hut)
	for i in 8: sim.folk.add_family(6)
	var p1: float = sim.soc.build_price(hut)
	check(p1 > p0, "more people than beds: homes are worth more (%.2f -> %.2f)" % [p0, p1])
	var g0: float = sim.soc.build_price(granary)
	check(g0 > 0.0, "stores short of a winter's eating: a granary has a price (%.2f)" % g0)
	var opts: Array = [{"structure": "totem_shrine"}, hut]
	opts.sort_custom(func(x, y): return sim.soc.build_price(x) > sim.soc.build_price(y))
	check(opts[0] == hut, "with the people outgrowing the beds, a home before a shrine")
	# the second cut: how many is the price's to say, possibility still gates
	check(sim.soc.plan_wants({"structure": "hut", "when": {"fewer": {"hut": 0}}}), "a home is wanted while the beds fall short, whatever the list's count says")
	check(not sim.soc.plan_wants({"structure": "hut", "when": {"pop": 9999}}), "but a condition that says it is possible still holds")
	var shrine := {"structure": "totem_shrine", "when": {"pop": 1}}
	var sh = sim.place_structure("totem_shrine", D.VILLAGE + Vector2(-160, -90))
	if sh != null:
		check(not sim.soc.plan_wants(shrine), "a shrine helps once: with one laid out, no second is wanted")

	# a site is priced by what it adds, not counting itself (builders go to the dearest: sim.site_for)
	var sp = _new_sim()
	sp.techs["farming"] = true
	var a = sp.add_structure("farm_plot", sp.dry_spot(D.VILLAGE + Vector2(300, 0)), false)
	a.paid = true
	var b2 = sp.add_structure("farm_plot", sp.dry_spot(D.VILLAGE + Vector2(380, 0)), false)
	b2.paid = true
	for u in sp.living().filter(func(o): return o.role == ""): sp.assign_gather(u, "food")
	sp.stock["food"] = 0.0
	check(sp.soc.site_price(a) > 0.0 and sp.soc.site_price(b2) > 0.0, "two field sites are each worth building while more hands gather food than the fields have places (%.2f)" % sp.soc.site_price(a))
	var rd: Dictionary = {"road": "packed"}
	check(sp.soc.site_price(a) > sp.soc.build_price(rd), "a field the tribe needs outbids a road")
	sp.dispose()

func test_wealth() -> void:
	print("\n== Wealth, output per head, the standard as conditions (society.gd, model §10) ==")
	var sim = _new_sim()
	var w0: float = sim.soc.wealth()
	sim.stock["goods"] += 10.0
	check(is_equal_approx(sim.soc.wealth() - w0, 10.0 * sim.soc.price_of("goods")), "goods in store add their trade price to the tribe's wealth")
	sim.soc.income = {"food": 50.0, "wood": 20.0}
	check(sim.soc.output_per_head() > 0.0, "output per head from what comes in a day (%.2f)" % sim.soc.output_per_head())
	check(sim.story.holds({"wealth": 1.0}) and not sim.story.holds({"wealth": 1e6}) and sim.story.holds({"standard": 0.0}) and sim.story.holds({"output": 0.5}), "wealth, standard and output are conditions a tier or a game master can ask for")
	var s: Dictionary = sim.soc.summary()
	check(s.has("wealth") and s.has("standard") and s.has("coverage"), "and the summary carries them")

func test_cookhouse_and_pots() -> void:
	print("\n== The cookhouse and pots (society.gd: food's consumption and losses) ==")
	var sim = _new_sim()
	sim.time = D.DAY_LEN * 0.3
	check(sim.soc.hunger_mult() == 1.0 and not sim.soc.weights(false).has("cook"), "no cookhouse: everyone eats as before, and nobody is sent to cook")
	sim.techs["pottery"] = true
	sim.evo.era = 2
	sim.stock["wood"] = 200.0
	sim.stock["stone"] = 50.0
	var ck = sim.place_structure("cookhouse", D.VILLAGE + Vector2(120, 60))
	if ck == null: ck = sim.place_structure("cookhouse", D.VILLAGE + Vector2(-150, 90))
	check(ck != null, "a cookhouse is laid out")
	ck.built = true
	sim.buildings_changed()
	check(float(sim.soc.weights(false).get("cook", 0.0)) > 0.0, "a cookhouse stands: cooking has a price")
	var u = sim.living().filter(func(x): return x.role == "")[0]
	check(sim.soc.assign_cook(u), "someone is sent to cook")
	for i in 60: sim.update_unit(u, 0.1)
	sim.soc._cache_hunger_t = -10.0
	check(u.inside == ck.id and sim.soc.hunger_mult() < 1.0, "the cook works indoors, and those fed eat less (x%.2f)" % sim.soc.hunger_mult())
	sim.stock["pots"] = 0.0
	var sp0: float = sim.spoil_rate()
	sim.stock["pots"] = float(sim.living().size())
	check(sim.spoil_rate() < sp0 * 0.6, "pots for all: stored food spoils at half the pace, in place of pottery's flat halving (%.5f -> %.5f)" % [sp0, sim.spoil_rate()])

func test_society_model() -> void:
	print("\n== The society model's formulas (docs/society.md, scripts/society_model.gd) ==")
	var SM = preload("res://scripts/society_model.gd")
	check(SM.benefit(0.0) == 0.0 and SM.benefit(1.0) == 1.0 and SM.benefit(1.7) == 1.0 and is_equal_approx(SM.benefit(0.5), 0.75), "benefit is concave: 0, 0.75 at half, 1 at full and above")
	check(SM.gain(1.0, 5.0, 10.0) == 0.0 and SM.gain(0.5, 0.0, 10.0) == 0.0 and SM.gain(0.5, 1.0, 0.0) == 0.0, "a covered need, no supply or no demand gain nothing")
	check(SM.gain(0.0, 1000.0, 1.0) <= 1.0 and is_equal_approx(SM.gain(0.9, 1000.0, 1.0), 1.0 - SM.benefit(0.9)), "a hand's gain is bounded by what the need lacks")
	check(SM.gain(0.2, 1.0, 10.0) > SM.gain(0.6, 1.0, 10.0), "the first hands on a need gain the most")
	var below := SM.order_demand(49.999, 0.01, 0.02, 50.0, 0.5, true)
	var at := SM.order_demand(50.0, 0.01, 0.02, 50.0, 0.5, true)
	check(absf(at - below) < 0.001 and SM.order_demand(50.0, 0.01, 0.02, 50.0, 0.5, false) == 0.0, "order's demand is continuous at the face-to-face limit, and a band without a Steward has none")
	check(SM.order_demand(500.0, 0.01, 0.02, 50.0, 0.5, true) / 500.0 > 2.0 * SM.order_demand(150.0, 0.01, 0.02, 50.0, 0.5, true) / 150.0, "past it, disputes grow faster than people")
	check(SM.order_span(100.0, 150.0, false, 1.4) == 1.0 and is_equal_approx(SM.order_span(300.0, 150.0, false, 1.4), 0.5) and SM.order_span(300.0, 150.0, true, 1.4) == 1.4, "an informal keeper's span shrinks past 150, an institution's doesn't")
	check(is_equal_approx(SM.land_output(10.0, 2.0, 0.0), 20.0) and SM.land_output(10.0, 2.0, 30.0) < 20.0 and SM.land_output(1000.0, 2.0, 30.0) <= 30.0, "land limits output: below n x f, never past Y")
	check(SM.land_marginal(10.0, 2.0, 30.0) < SM.land_marginal(1.0, 2.0, 30.0), "each hand on the same land adds less")
	check(is_equal_approx(SM.food_share(2.0, 0.06), 0.53), "the food share is (1 + m) / R")
	check(is_equal_approx(SM.food_per_day(29.7, 0.0, 0.004, 3.0, 38.0), 29.7 * 3.0 / 38.0) and SM.food_per_day(29.7, 2000.0, 0.004, 3.0, 38.0) > SM.food_per_day(29.7, 0.0, 0.004, 3.0, 38.0), "food a day: the day's hunger at rest, and more with the walk")
	# the parameters keep the model's budget: band to town multiplies the food worker's day by 3 +- 0.3
	var S: Dictionary = preload("res://scripts/config.gd").load_cfg("society")
	var lv: Dictionary = S["levels"]
	var climb: float = SM.factor_product(lv["town"]["factors"]) / SM.factor_product(lv["band"]["factors"]) * (1.0 - float(lv["town"]["walk"])) / (1.0 - float(lv["band"]["walk"]))
	check(absf(climb - 3.0) <= 0.3, "the productivity budget multiplies to x3 +- 0.3 from band to town (x%.2f)" % climb)
	for k in lv:
		if k == "_doc": continue
		check(lv[k]["hands"].size() == 8 and S["targets"].has(k), "level %s has every need's hands and a target row" % k)

func test_perf() -> void:
	print("\n== A city stays fast (the city plan, step 4) ==")
	var sim = _new_sim()
	sim.life.on = true
	sim.careers.on = true
	for p in sim.predators: p.fled = true
	sim.research("farming")
	sim.appoint(sim.living()[0], "steward")
	var i := 0
	while sim.pop_cap() < 220 and i < 200:
		var h = sim.add_structure("longhouse", sim.dry_spot(D.VILLAGE + Vector2.from_angle(i * 0.7) * (160.0 + i * 3.0)))
		sim.complete_structure(h, null)
		i += 1
	while sim.living().size() < 200: sim.folk.add_family(6)
	sim.stock["food"] = 3000.0
	# the helpers behind it agree with a plain scan
	var p0: Vector2 = sim.living()[5].pos
	var near: Array = sim.units_near(p0, 150.0)
	var plain: Array = sim.living().filter(func(u): return u.pos.distance_to(p0) <= 150.0)
	check(near.size() == plain.size() and plain.all(func(u): return u in near), "units_near() finds the same people as a scan (%d)" % near.size())
	check(sim.built_of("longhouse").size() == i, "built_of() lists our built longhouses")
	var fire = sim.add_structure("bonfire", sim.dry_spot(D.VILLAGE + Vector2(30, 30)))
	sim.complete_structure(fire, null)
	check(fire in sim.built_of("bonfire"), "and sees a new one at once")
	sim.time = D.DAY_LEN * 0.3
	for k in 100: sim.tick(0.05)
	var t0 := Time.get_ticks_usec()
	for k in 100: sim.tick(0.05)
	var ms := (Time.get_ticks_usec() - t0) / 1000.0 / 100.0
	print("  200 people at work: %.2f ms a tick" % ms)
	check(ms < 16.0, "200 people at work tick in under 16 ms (%.2f; 10 before the lists were shared)" % ms)
	check(sim.check_invariants().is_empty(), "invariants hold: %s" % str(sim.check_invariants()))
	sim.dispose()

func test_city_path() -> void:
	print("\n== The city's victory: a thousand held through a winter (the city plan, step 6) ==")
	var sim = _new_sim()
	var city: Array = sim.legacy.progress().filter(func(p): return p["path"] == "city")
	check(city.size() == 1 and city[0]["conds"].size() == 4 and not city[0]["conds"].any(func(c): return c["done"] and not c["text"].contains("road")), "the city path is listed, nothing done yet")
	sim.hz.level = "normal"
	var n: int = sim.living().size()
	sim.time = D.DAY_LEN * sim.hz.SEASON_DAYS * 3 + 5.0 # (winter)
	for k in 3:
		sim.legacy.check_t = 0.0
		sim.legacy.update(0.1)
	check(sim.legacy.held_winter == 0, "nothing is held until the winter is over")
	sim.time = D.DAY_LEN * sim.hz.SEASON_DAYS * 4 + 5.0 # (spring)
	sim.legacy.check_t = 0.0
	sim.legacy.update(0.1)
	check(sim.legacy.held_winter == n, "spring: the tribe held %d through the winter" % sim.legacy.held_winter)
	var conds: Array = sim.legacy.progress().filter(func(p): return p["path"] == "city")[0]["conds"]
	check(conds[1]["text"].contains(str(n)) and not conds[1]["done"], "the condition counts them against a thousand (%s)" % conds[1]["text"])
	# every settlement joined to the city by road
	var c = E.Contract.new()
	c.id = 9997
	c.kind = "settle"
	c.status = "done"
	c.site = sim.dry_spot(D.VILLAGE + Vector2(900, 300))
	sim.contracts.list.append(c)
	check(sim.roads.linked(0.8) == [0, 1], "an outpost with no road to it is not joined")
	for k in sim.roads.plan(D.VILLAGE, c.site, 2): sim.roads.level[k] = 2
	check(sim.roads.share_paved(D.VILLAGE, c.site) >= 0.8 and sim.roads.linked(0.8) == [1, 1], "a packed road along the way joins it (%.0f%% paved)" % (sim.roads.share_paved(D.VILLAGE, c.site) * 100.0))
	var rc: Dictionary = sim.legacy.progress().filter(func(p): return p["path"] == "city")[0]["conds"][3]
	check(rc["done"] and rc["text"].contains("1 / 1"), "and the city path's road condition is met (%s)" % rc["text"])
	sim.dispose()

func test_outside_first() -> void:
	print("\n== Raiders go for what's outside the wall first ==")
	var sim = _new_sim()
	var cid: String = sim.rivals.clans.keys()[0]
	var c: Dictionary = sim.rivals.clans[cid]
	sim.research("farming")
	var plot = sim.add_structure("farm_plot", sim.dry_spot(D.VILLAGE + Vector2(-380, 60)))
	sim.complete_structure(plot, null)
	var none_without_wall := true
	for k in 20:
		if sim.rivals.outside_target(c) != null: none_without_wall = false
	check(none_without_wall, "an open camp is raided at its heart")
	sim.walls.ring("palisade", D.VILLAGE, 200.0, "village", true)
	check(sim.inside_wall(D.VILLAGE) and not sim.inside_wall(plot.pos), "the wall rings the village, the field lies outside")
	var aimed := false
	for k in 40:
		var t = sim.rivals.outside_target(c)
		if t == plot:
			aimed = true
			break
	check(aimed, "a walled village's raiders aim for the field outside")
	var w = sim.spawn_predator(plot.pos)
	w.kind = "warrior"
	w.clan = cid
	w.raid = true
	w.aim_id = plot.id
	sim.stock["food"] = 50.0
	sim.rivals.steal(w)
	check(not plot.built and plot.progress > 0.0 and w.loot, "they put the field to the torch and make off with food")
	check(c["ledger"].any(func(e): return e["kind"] == "torched"), "the clan remembers it")
	# against a big tribe, another clan that hates us joins the raid
	var ids: Array = sim.rivals.clans.keys()
	var o: Dictionary = sim.rivals.clans[ids[1]]
	for cl in [c, o]:
		cl["met"] = true
		cl["relation"] = -30.0
		cl["warriors"] = 6
		cl["pop"] = 14
	sim.predators.clear()
	sim.rivals.launch_raid(c, 0, 0.8)
	check(not sim.predators.any(func(p): return p.clan == ids[1]), "a band likely to win raids alone")
	c["warriors"] = 6
	sim.predators.clear()
	sim.rivals.launch_raid(c, 0, 0.3)
	check(sim.predators.any(func(p): return p.clan == ids[1] and p.raid) and sim.predators.any(func(p): return p.clan == cid and p.raid), "a band likelier to lose: the clans band together (%d raiders)" % sim.predators.size())
	sim.dispose()

func test_house_fire() -> void:
	print("\n== Fire leaps between packed buildings ==")
	var sim = _new_sim()
	var mid: Vector2 = sim.dry_spot(D.VILLAGE + Vector2(-400, 300))
	var src = sim.add_structure("hut", mid, true)
	var ring: Array = []
	for k in 8:
		ring.append(sim.add_structure("hut", mid + Vector2.from_angle(k * TAU / 8) * 48.0, true)) # (huts touching)
	var far = sim.add_structure("hut", mid + Vector2(400, 0), true)
	sim.nat.set_alight(src)
	check(not src.built and sim.nat.blazing.has(src.id), "a hut catches fire")
	sim.nat._house_fires(float(sim.nat.C["house_fire"]["leap_secs"]) + 0.1)
	var caught: int = ring.filter(func(h): return not h.built).size()
	check(caught >= 1, "the fire leaps to huts packed beside it (%d of 8)" % caught)
	for k in 5: sim.nat._house_fires(float(sim.nat.C["house_fire"]["leap_secs"]) + 0.1)
	check(far.built, "a hut standing apart is spared")
	sim.dispose()

func test_depart_needs_who() -> void:
	print("\n== A departure names who leaves ==")
	var sim = _new_sim()
	var n: int = sim.living().size()
	sim.story.run([{"depart": true}], null)
	sim.story.run([{"depart": true, "who": "all"}], null)
	check(sim.living().filter(func(u): return u.role == "leaving").is_empty() and sim.living().size() == n, "no who, or all: nobody walks away")
	var u = sim.living().filter(func(x): return x.role == "")[0]
	sim.story.run([{"depart": true, "who": "id:%d" % u.id}], null)
	check(u.role == "leaving", "one named family leaves")
	# a crisis order is not kept waiting by a morning stretch
	sim.life.on = true
	var w = sim.living().filter(func(x): return x.role == "")[0]
	w.wake_until = sim.time + 4.0
	check(sim.life.waking(w), "a moment to stretch on waking")
	w.job = {"type": "move", "to": w.pos + Vector2(50, 0), "crisis": true}
	check(not sim.life.waking(w), "but not when the chieftain gives an order in a crisis")
	sim.dispose()

func test_strife() -> void:
	print("\n== A big tribe in low spirits rises ==")
	var sim = _new_sim()
	sim.life.on = true
	while sim.living().size() < int(sim.RULES["strife"]["min_pop"]): sim.folk.add_family(6)
	sim.folk.mood = 20.0
	var days := float(sim.RULES["strife"]["days"]) * D.DAY_LEN
	sim.life._strife(sim.living(), days * 0.5)
	check(sim.life.pending == "", "not at once")
	sim.life._strife(sim.living(), days * 0.6)
	check(sim.life.pending == "strife", "after a day of gloom the town rises")
	var view: Dictionary = sim.event_def("strife")
	check(view.get("options", []).size() == 3, "the chieftain must answer: feast, hear them, or stand firm")
	sim.life.pending = ""
	var m0: float = sim.folk.mood
	sim.stock["goods"] = 10.0
	sim.resolve_event("strife", 1)
	check(sim.folk.mood > m0 and sim.stock["goods"] < 10.0, "heard at the council, the tribe takes heart (mood %d -> %d)" % [roundi(m0), roundi(sim.folk.mood)])
	sim.dispose()

func test_dilemma_spacing() -> void:
	print("\n== A breath between dilemmas; the urgent don't wait ==")
	var sim = _new_sim()
	sim.time = D.DAY_LEN * 3.3
	sim.last_posed_t = sim.time - 1.0 # (one was just answered)
	sim.story.pending.append("wanderers")
	sim.check_events()
	check(sim.pending_event == "" and sim.story.pending.size() == 1, "within the gap an ordinary dilemma waits in its queue")
	sim.story.pending.append("strife")
	sim.check_events()
	check(sim.pending_event == "strife" and sim.story.pending == ["wanderers"], "an urgent one comes at once (unrest)")
	sim.pending_event = ""
	sim.paused = false
	sim.check_events()
	check(sim.pending_event == "", "and resets the gap")
	sim.time += float(sim.RULES["dilemmas"]["min_gap_hours"]) * D.DAY_LEN / 24.0 + 0.1
	sim.check_events()
	check(sim.pending_event == "wanderers", "once the gap has passed the waiting one is asked")
	sim.pending_event = ""
	sim.time = D.DAY_LEN * 0.6
	sim.last_posed_t = sim.time - 1.0
	check(sim.dilemma_gap_ok(), "day one has no gap: the opening teaches the rhythm")
	sim.dispose()

func test_director_bored() -> void:
	print("\n== Too quiet for too long: something stirs ==")
	var sim = _new_sim()
	sim.director.on = true
	sim.hz.level = "normal"
	sim.time = D.DAY_LEN * 10.3
	sim.stock["food"] = 500.0
	sim.folk.mood = 70.0
	var cid: String = sim.rivals.clans.keys()[0]
	var c: Dictionary = sim.rivals.clans[cid]
	c["met"] = true
	c["relation"] = -30.0
	c["warriors"] = 5
	sim.predators.clear()
	var checks := 0
	while not sim.director.bored() and checks < 200:
		sim.director.tension = 0.0
		sim.director.check_t = 0.0
		if sim.director.calm_t >= float(sim.director.C["bored"]["days"]) * D.DAY_LEN - 5.0: break
		sim.director.update(0.01)
		checks += 1
	sim.director.check_t = 0.0
	sim.director.update(0.01)
	check(sim.predators.any(func(p): return p.clan == cid and p.raid), "after days of calm the clan that hates us most sends its war band (%d checks)" % checks)
	check(sim.director.calm_t == 0.0 and sim.director.stir_ready > sim.time, "then the quiet starts over, and nothing more stirs for a while")
	sim.dispose()

func test_flood_homes() -> void:
	print("\n== Homes are laid out clear of the spring flood ==")
	var sim = _new_sim()
	var band: float = sim.nat.flood_band()
	check(band > sim.wet_reach(), "the flood reaches further than the river's everyday edge (%d vs %d)" % [roundi(band), roundi(sim.wet_reach())])
	var spots: Array = []
	for i in 12:
		var p: Vector2 = sim.improve.spot("hut", "village")
		if p == Vector2.INF: break
		spots.append(p)
		sim.add_structure("hut", p, true)
	check(not spots.is_empty() and spots.all(func(p): return D.river_dist(p) >= band + float(D.STRUCTURES["hut"]["r"]) - 0.5), "every hut the Steward lays out stands beyond it (%d laid out)" % spots.size())
	# an outpost's own huts, raised by its contract, keep clear of the flood and of each other
	var c = E.Contract.new()
	c.id = 9998
	c.site = _by_river(400, band * 0.6)
	var placed: Array = []
	for i in 6:
		var p: Vector2 = sim.contracts._slot_for(c, "hut")
		placed.append(p)
		sim.add_structure("hut", p, true)
	check(placed.all(func(p): return D.river_dist(p) >= band + float(D.STRUCTURES["hut"]["r"]) - 0.5), "an outpost by the river builds its huts beyond the flood")
	var tight := false
	for i in placed.size():
		for j in range(i + 1, placed.size()):
			if placed[i].distance_to(placed[j]) < float(D.STRUCTURES["hut"]["r"]) * 2.0: tight = true
	check(not tight, "and not on top of each other")
	# no upgrading a home where it would stand in the flood or crowd its neighbours
	var wet = sim.add_structure("hut", _by_river(-300, band * 0.7), true)
	check(not sim.improve.room_to_grow(wet, "longhouse"), "a hut in the flood band is not made a longhouse")
	sim.dispose()

func test_weapons() -> void:
	print("\n== Weapons: invented, a knack for each, mastery that rises with use ==")
	var sim = _new_sim()
	sim.predators.clear()
	var folk: Array = sim.living().filter(func(u): return u.role == "")
	var u = folk[0]
	check(sim.arms.open_ids() == ["club"], "at first the tribe has only clubs")
	check(folk.all(func(o): return sim.arms.wielded(o)["id"] == "club" and sim.arms.lv(o, "club") == o.lv("combat")), "everyone carries a club, as good with it as they are at fighting")
	var ks: Array = []
	for o in folk:
		for w in sim.arms.weapons(): ks.append(sim.arms.knack(o, w["id"]))
	check(ks.all(func(k): return k >= 0.4 and k <= 2.2) and ks.max() - ks.min() > 0.3, "people have different knacks (%.2f..%.2f)" % [ks.min(), ks.max()])
	var twin = sim.make_unit({"name": u.name, "traits": u.traits, "hp": 50, "atk": 5, "def": 2, "spd": 1.0, "skills": {}}, D.VILLAGE)
	twin.id = u.id
	twin.knack.clear()
	sim.arms.init_unit(twin)
	check(twin.knack == u.knack, "a knack is the person's own, not the game's dice")
	var atk0: float = sim.unit_atk(u)
	sim.inv.discover("spear", u)
	check(sim.arms.open("spear") and sim.arms.can_use(u, "spear"), "the spear invention opens the spear")
	sim.arms.set_wield(u, "spear")
	check(sim.arms.wielded(u)["id"] == "spear" and sim.arms.reach(u) > 24.0 and sim.unit_atk(u) > atk0, "a spear strikes farther and harder than a club (%.1f > %.1f)" % [sim.unit_atk(u), atk0])
	check(not sim.arms.set_wield(u, "laser") and u.wield == "spear" and sim.arms.set_wield(u, ""), "an unknown weapon is refused; \"\" is their own choice")
	u.skills["forage"]["lv"] = 0
	sim.inv.discover("sling", u)
	sim.arms.set_wield(u, "sling")
	check(sim.arms.wielded(u)["id"] != "sling" and sim.arms.ranged(u).is_empty(), "told to carry a sling they can't aim, they keep a weapon they can use")
	sim.arms.set_wield(u, "spear")
	# mastery: practice, the knack, the levels, the first master
	var a = folk[1]
	var b = folk[2]
	a.knack["spear"] = 1.7
	b.knack["spear"] = 0.6
	sim.arms.practice(a, "spear", 40.0)
	sim.arms.practice(b, "spear", 40.0)
	check(sim.arms.lv(a, "spear") > sim.arms.lv(b, "spear"), "the gifted learn a weapon faster (Lv.%d vs Lv.%d)" % [sim.arms.lv(a, "spear"), sim.arms.lv(b, "spear")])
	var lv_a: int = sim.arms.lv(a, "spear")
	sim.arms.set_wield(a, "spear")
	var atk_a: float = sim.arms.atk_mult(a)
	var cd_a: float = sim.arms.cd(a)
	sim.arms.practice(a, "spear", 60.0)
	check(sim.arms.lv(a, "spear") > lv_a and sim.arms.atk_mult(a) > atk_a and sim.arms.cd(a) < cd_a, "a higher mastery hits harder and quicker")
	var feats: int = sim.inv.feats.size()
	sim.arms.practice(a, "spear", 5000.0)
	check(sim.arms.lv(a, "spear") == int(sim.arms.C["mastery"]["max_lv"]) and sim.arms.mastered.has("spear") and sim.inv.feats.size() == feats + 1, "a master of the spear: the tribe's first is an achievement")
	sim.arms.practice(b, "spear", 5000.0)
	check(sim.inv.feats.size() == feats + 1, "the second master is no new achievement")
	sim.arms.practice(a, "nope", 5.0)
	sim.arms.practice(a, "spear", NAN)
	# blows practise the weapon carried
	var at: Vector2 = sim.dry_spot(D.VILLAGE + Vector2(260, 160))
	var wolf = sim.spawn_predator(at)
	wolf.kind = "wolf"
	wolf.name = "wolf"
	wolf.spd = 0.0
	wolf.atk = 0.0
	wolf.hp = 100000.0
	wolf.max_hp = 100000.0
	var c = folk[3]
	sim.arms.set_wield(c, "spear")
	var xp0: float = float(c.arms["spear"]["xp"]) + 100.0 * sim.arms.lv(c, "spear")
	c.pos = sim.dry_spot(at + Vector2(-20, 0))
	sim.assign_attack(c, wolf)
	for k in 100:
		wolf.fleeing = false # (wolves slink off at dawn: this one stays to be fought)
		sim.tick(0.05)
	check(float(c.arms["spear"]["xp"]) + 100.0 * sim.arms.lv(c, "spear") > xp0, "fighting with a spear trains the spear")
	# ranged at any foe, not just a band's beast
	var d = folk[4]
	d.skills["forage"]["lv"] = 5
	sim.inv.discover("bow", d)
	sim.arms.set_wield(d, "bow")
	d.pos = sim.dry_spot(at + Vector2(-260, 0))
	sim.assign_attack(d, wolf)
	sim.hunt.shots.clear()
	var shot := false
	var closest := 1e9
	for k in 200:
		wolf.fleeing = false
		sim.tick(0.05)
		closest = minf(closest, d.pos.distance_to(wolf.pos))
		if sim.hunt.shots.any(func(sh): return sh["weapon"] == "bow"): shot = true
	check(shot and closest > 24.0 and sim.arms.lv(d, "bow") + float(d.arms["bow"]["xp"]) > 0.0, "an archer shoots a wolf from afar (closest %d)" % roundi(closest))
	# a game master: story actions and the summary
	sim.story.run([{"wield": "club", "who": "name:" + b.name}, {"arms_xp": {"bow": 30.0, "nope": 4.0}, "who": "name:" + b.name}, {"wield": 7}], null)
	check(b.wield == "club" and float(b.arms["bow"]["xp"]) + sim.arms.lv(b, "bow") > 0.0, "story actions tell people what to carry and train them")
	var sm: Dictionary = sim.arms.summary()
	check(sm["weapons"].has("bow") and sm["people"].size() == folk.size() and sm["people"][0]["weapons"].has("spear") and sm["mastered"].has("spear"), "arms.summary() for a game master")
	sim.dispose()

func test_back_to_the_kill() -> void:
	print("\n== A hunter goes back to the kill after hauling a load ==")
	var sim = _new_sim()
	sim.predators.clear()
	var far: Vector2 = sim.dry_spot(D.VILLAGE + Vector2(420, 200))
	var deer = sim.add_node("carcass", "food", far, 35)
	deer.from_deer = true
	sim.add_node("bush", "food", sim.dry_spot(D.VILLAGE + Vector2(40, 30)), 20) # (closer to home than the kill)
	var u = sim.living().filter(func(x): return x.role == "")[0]
	u.pos = sim.dry_spot(far + Vector2(-20, 0))
	sim.assign_gather(u, "food", {"node_id": deer.id})
	var hauled := false
	var back := false
	for k in 6000:
		sim.tick(0.05)
		if u.job.get("type", "") != "gather": break
		if not hauled and u.job["phase"] == "deliver" and u.carry_amt == 0: hauled = true
		if u.job["phase"] == "deliver": continue
		if u.carry_amt == 0 and deer.amount < 35 and deer.amount >= 1 and u.pos.distance_to(D.VILLAGE) < 200: hauled = true
		if hauled and u.pos.distance_to(far) < 20:
			back = true
			break
	check(deer.amount < 35, "the hunter butchered and hauled some of the meat")
	check(back, "and walked back to the same carcass for the rest, not to the berry bush by the village")

func test_band_hunt() -> void:
	print("\n== A band hunts a saber-tooth ==")
	var sim = _new_sim()
	sim.predators.clear()
	var cfg: Dictionary = sim.hunt.rules_for("tiger")
	check(not cfg.is_empty() and sim.hunt.rules_for("wolf").is_empty(), "the saber-tooth has tactics, wolves are fought straight on")
	var at: Vector2 = sim.dry_spot(D.VILLAGE + Vector2(260, 160))
	var tiger = sim.spawn_predator(at)
	tiger.spd = 0.0 # (stays put: this tests the band, not the chase)
	var band: Array = sim.living().filter(func(u): return u.role == "").slice(0, 3)
	for i in band.size():
		band[i].pos = sim.dry_spot(at + Vector2(-420 + i * 40, -60 + i * 70))
		band[i].max_hp = 1000.0 # (tough: nobody falls back before that part of the test)
		band[i].hp = band[i].max_hp
		sim.assign_attack(band[i], tiger)
	sim.tick(0.05)
	check(sim.hunt.bands.has(tiger.id) and not sim.hunt.bands[tiger.id]["go"], "three sent against it muster first instead of running at it")
	var b: Dictionary = sim.hunt.bands[tiger.id]
	check(b["rally"].distance_to(at) > float(cfg["engaged_r"]), "the rally point is out of the beast's reach")
	var early := false
	var gathered_at_go := false
	for k in 400:
		sim.tick(0.05)
		if not b["go"] and band.any(func(u): return u.pos.distance_to(at) < float(cfg["engaged_r"])): early = true
		if b["go"]:
			gathered_at_go = band.all(func(u): return u.pos.distance_to(b["rally"]) <= float(cfg["gather_r"]) + 1.0)
			break
	check(not early and b["go"] and gathered_at_go, "nobody goes in alone: they charge once all are at the rally point")
	check(sim.hunt.summary().size() == 1 and sim.hunt.summary()[0]["charging"], "the band shows in hunt.summary()")
	var spots: Array = band.map(func(u): return sim.hunt.spot(u, tiger))
	var spread := true
	for i in spots.size():
		for j in range(i + 1, spots.size()): spread = spread and spots[i].distance_to(spots[j]) > 15.0
	check(spread, "each takes a different place round the beast")
	tiger.hp = 100000.0
	for k in 200: sim.tick(0.05)
	check(band.all(func(u): return u.pos.distance_to(at) <= 24.0), "the band is round it, close enough to strike")
	check(sim.hunt.dmg_mult(band[0], tiger) > 1.2, "blows hit harder with others on its flanks (x%.2f)" % sim.hunt.dmg_mult(band[0], tiger))
	check(sim.battle.has(band[0]) and sim.battle.has(tiger) and sim.battle.coalition(tiger) == "beasts:tiger", "once they close with it the fight is a battle, the saber-tooth a side of its own")
	band[1].hp = band[1].max_hp * 0.15
	band[1].last_hit_t = -100.0
	for k in 40: sim.tick(0.05)
	check(sim.battle.state_of(band[1]) == "back" and band[1].pos.distance_to(at) > sim.battle.reach_of(tiger) + 4.0 and band[1].job.get("type", "") == "attack"
		and sim.battle.state_of(band[0]) == "in", "the badly hurt one falls back while the others keep it busy")
	tiger.hp = 1.0
	for k in 40: sim.tick(0.05)
	check(tiger.dead, "the beast falls")
	for k in roundi(float(sim.battle.C["over_secs"]) / 0.05) + 40: sim.tick(0.05)
	check(sim.battle.battles.is_empty() and not sim.hunt.bands.has(tiger.id), "the battle ends and the band breaks up")
	sim.dispose()
	# alone: a match for it goes straight in; anyone else calls for help and won't go in alone
	sim = _new_sim()
	sim.predators.clear()
	var t2 = sim.spawn_predator(at)
	t2.spd = 0.0
	var champ = sim.living().filter(func(u): return u.role == "")[0]
	champ.atk = 200.0
	champ.pos = sim.dry_spot(at + Vector2(-200, 0))
	check(sim.hunt.can_solo(champ, t2), "a champion is a match for a saber-tooth")
	sim.assign_attack(champ, t2)
	sim.tick(0.05)
	check(sim.hunt.bands[t2.id]["go"] and sim.hunt.spot(champ, t2) == t2.pos, "a match for it goes straight in alone")
	sim.dispose()
	sim = _new_sim()
	sim.predators.clear()
	t2 = sim.spawn_predator(at)
	t2.spd = 0.0
	var lone = sim.living().filter(func(u): return u.role == "")[0]
	lone.pos = sim.dry_spot(at + Vector2(-200, 0))
	check(not sim.hunt.can_solo(lone, t2), "an ordinary villager is no match for one")
	sim.assign_attack(lone, t2)
	sim.tick(0.05)
	check(sim.hunt.bands[t2.id]["called"], "sent alone, they call for help")
	var went_alone := false
	var outcome := false
	for k in 300:
		sim.tick(0.05)
		var on_it: int = sim.living().filter(func(u): return u.job.get("type", "") == "attack" and u.job.get("target_id", -1) == t2.id).size()
		if on_it <= 1 and lone.pos.distance_to(t2.pos) < 50.0: went_alone = true
		if on_it >= 2 or lone.job.get("type", "") != "attack":
			outcome = true
			break
	check(not went_alone and outcome, "they don't go in alone: help comes, or they back off")
	sim.dispose()
	# someone alone the beast comes for runs to the others
	sim = _new_sim()
	sim.predators.clear()
	var t3 = sim.spawn_predator(at)
	var prey = sim.living().filter(func(u): return u.role == "")[0]
	for u in sim.living():
		if u != prey and u.pos.distance_to(at) < 300.0: u.pos = sim.dry_spot(D.VILLAGE)
	prey.pos = sim.dry_spot(at + Vector2(-110, 0))
	sim.assign_move(prey, prey.pos + Vector2(0, 30))
	for k in 200: # (it creeps up unseen, then springs: test_tiger_stalks)
		sim.tick(0.05)
		if prey.job.get("flee", false): break
	check(t3.prey_id == prey.id and prey.job.get("flee", false) and prey.job["to"].distance_to(t3.pos) > prey.pos.distance_to(t3.pos) - 40.0,
		"alone with a saber-tooth on them, they run to the others")
	sim.dispose()
	# archers: good hunters shoot from afar once the tribe has a sling (farther with a bow)
	sim = _new_sim()
	sim.predators.clear()
	var t4 = sim.spawn_predator(at)
	t4.spd = 0.0
	t4.hp = 100000.0
	t4.max_hp = 100000.0
	var crew: Array = sim.living().filter(func(u): return u.role == "").slice(0, 3)
	var archer = crew[2]
	check(sim.hunt.weapon(archer).is_empty(), "no weapon, no archers")
	archer.skills["forage"]["lv"] = 5
	archer.knack["sling"] = 1.5 # (a born slinger: knacks come with the person, arms.gd)
	sim.inv.discover("sling", archer)
	check(sim.hunt.weapon(archer).get("id", "") == "sling" and sim.hunt.weapon(crew[0]).is_empty() == (crew[0].lv("forage") < 3), "a good hunter with a sling is an archer, others aren't")
	for i in crew.size():
		crew[i].pos = sim.dry_spot(at + Vector2(-380 + i * 40, -40 + i * 40))
		crew[i].max_hp = 1000.0
		crew[i].hp = 1000.0
		sim.assign_attack(crew[i], t4)
	var shot := false
	var kept := true
	var in_battle := false
	for k in 500:
		sim.tick(0.05)
		if sim.battle.state_of(archer) == "in": in_battle = true
		if not sim.hunt.shots.is_empty(): shot = true
		if sim.hunt.bands.has(t4.id) and sim.hunt.bands[t4.id]["go"] and shot and archer.pos.distance_to(t4.pos) < float(sim.hunt.weapon(archer)["keep"]) - 5.0: kept = false
	check(shot and kept and archer.pos.distance_to(t4.pos) <= float(sim.hunt.weapon(archer)["range"]), "the archer shoots from afar, out of its reach (%d away)" % roundi(archer.pos.distance_to(t4.pos)))
	check(in_battle, "the archer fights in the battle (battle.gd's missiles: the shot clear of a big beast ringed by our own)")
	check(sim.hunt.summary()[0]["archers"].has(archer.id), "archers show in hunt.summary()")
	sim.inv.discover("bow", archer)
	archer.knack["bow"] = archer.knack["sling"] # (knacks are hashed from the person: make the two equal, so the weapons' own ratings decide)
	archer.arms["bow"] = archer.arms["sling"].duplicate()
	check(sim.hunt.weapon(archer).get("id", "") == "bow", "with the bow (equally apt) they shoot with that")
	sim.dispose()

func test_tiger_stalks() -> void:
	print("\n== A saber-tooth stalks someone alone and won't take on a crowd ==")
	var sim = _new_sim()
	sim.predators.clear()
	var st: Dictionary = sim.hunt.stalk_rules("tiger")
	check(not st.is_empty() and sim.hunt.stalk_rules("wolf").is_empty(), "the saber-tooth stalks; wolves don't")
	var folk: Array = sim.living().filter(func(u): return u.role == "")
	for o in folk: sim.set_job(o, {"type": "move", "to": sim.dry_spot(D.VILLAGE), "hold": true})
	var lone = folk[0]
	var spot: Vector2 = sim.dry_spot(D.VILLAGE + Vector2(520, 260))
	lone.pos = spot
	sim.set_job(lone, {"type": "move", "to": spot, "hold": true})
	var lair: Vector2 = spot
	for a in 16: # (a spot 250 off on the same side of the water)
		var q: Vector2 = sim.dry_spot(spot + Vector2.from_angle(a * TAU / 16.0) * 250.0)
		if D.same_side(q, spot) and q.distance_to(spot) > 200.0 and q.distance_to(D.VILLAGE) > spot.distance_to(D.VILLAGE) - 100.0:
			lair = q
			break
	var tiger = sim.spawn_predator(lair)
	for k in 30: sim.tick(0.05)
	check(tiger.stalk_id == lone.id and sim.hunt.hidden(tiger), "it picks the one alone out in the open and creeps up on them unseen")
	check(not sim.active_predators_near(lone.pos, 800.0).has(tiger) and not lone.job.get("flee", false) and tiger.prey_id < 0, "nobody knows it is there: no alarm, nobody runs")
	var p0: Vector2 = tiger.pos
	sim.tick(0.05)
	check(tiger.pos.distance_to(p0) <= tiger.spd * float(st["creep"]) * 0.05 * 1.1 + 0.01, "it creeps, slower than it runs")
	var sprung := false
	for k in 600:
		sim.tick(0.05)
		if tiger.pounced: sprung = true
		if lone.hp < lone.max_hp: break
	check(sprung and lone.hp < lone.max_hp and not sim.hunt.hidden(tiger), "close enough, it springs and mauls them, and is seen")
	check(sim.log_lines.any(func(l): return "sprang on" in String(l["text"])), "the spring is told in the chronicle")
	for k in 3: sim.tick(0.05)
	var held_at: Vector2 = lone.pos
	var hp_held: float = lone.hp
	var tiger_hp: float = tiger.hp
	for k in 30: sim.tick(0.05)
	check(sim.hunt.pinned(lone) and sim.hunt.pinning(tiger) and lone.pos.distance_to(held_at) < 1.0, "nobody near: it holds them down, and they can't run")
	check(not sim.battle.has(lone) and not sim.battle.has(tiger) and tiger.hp == tiger_hp and lone.hp < hp_held, "pinned, they can't strike back, and it mauls them")
	var helpers: Array = folk.slice(1, 3)
	for h in helpers:
		h.pos = sim.dry_spot(tiger.pos + Vector2(30, 20 * helpers.find(h)))
		sim.set_job(h, {"type": "move", "to": h.pos, "hold": true})
	for k in 4: sim.tick(0.05)
	check(tiger.rest_t > 0.0 and tiger.prey_id < 0 and not tiger.pounced and not sim.hunt.pinned(lone), "when others come it lets go and gives up")
	var d0: float = tiger.pos.distance_to(lone.pos)
	for k in 60: sim.tick(0.05)
	check(tiger.pos.distance_to(lone.pos) > d0 + 40.0 and tiger.stalk_id < 0, "and slinks off, hunting nobody for a while")
	check(sim.hunt.stalkers().size() == 1 and sim.hunt.stalkers()[0]["resting"] > 0.0, "hunt.stalkers() for a game master")
	sim.dispose()
	# alone, with nobody coming: it kills them
	sim = _new_sim()
	sim.predators.clear()
	folk = sim.living().filter(func(u): return u.role == "")
	for o in folk: sim.set_job(o, {"type": "move", "to": sim.dry_spot(D.VILLAGE), "hold": true})
	lone = folk[0]
	lone.pos = spot
	sim.set_job(lone, {"type": "move", "to": spot, "hold": true})
	tiger = sim.spawn_predator(lair)
	for k in 1200:
		sim.tick(0.05)
		if lone.dead: break
	for k in 4: sim.tick(0.05)
	check(lone.dead and tiger.hp >= tiger.max_hp and tiger.rest_t > 0.0, "alone with nobody coming, the one it springs on dies, and it goes home sated (%d hp left)" % roundi(lone.hp))
	sim.dispose()
	# with company it leaves them be
	sim = _new_sim()
	sim.predators.clear()
	folk = sim.living().filter(func(u): return u.role == "")
	for o in folk: sim.set_job(o, {"type": "move", "to": sim.dry_spot(D.VILLAGE), "hold": true})
	var three: Array = folk.slice(0, 3)
	for i in three.size():
		three[i].pos = sim.dry_spot(spot + Vector2(i * 30, 0))
		sim.set_job(three[i], {"type": "move", "to": three[i].pos, "hold": true})
	tiger = sim.spawn_predator(lair)
	for k in 200: sim.tick(0.05)
	check(tiger.stalk_id < 0 and three.all(func(u): return u.hp >= u.max_hp), "three together: it doesn't go for any of them")
	tiger.hit_t = sim.time
	check(not sim.hunt.lurks(tiger), "struck, it turns on whoever is near (the plain rules)")
	tiger.hit_t = -100.0
	tiger.stalk_id = three[0].id
	tiger.spotted = true
	check(not sim.hunt.hidden(tiger), "a lookout's spotting gives it away")
	sim.dispose()

func test_danger_adapts() -> void:
	print("\n== Remembered danger: the tribe marks where it was struck, weighs it, prices it, hunts the man-eater ==")
	var sim = _new_sim()
	sim.predators.clear()
	var Dg = sim.danger
	var folk: Array = sim.living().filter(func(u): return u.role == "")
	for o in folk: sim.set_job(o, {"type": "move", "to": sim.dry_spot(D.VILLAGE), "hold": true})
	var spot: Vector2 = sim.dry_spot(D.VILLAGE + Vector2(520, 260))
	var tiger = sim.spawn_predator(sim.dry_spot(spot + Vector2(200, 0)))
	var u = folk[0]
	u.pos = spot
	sim.blow_on_unit(tiger, u, 5.0)
	check(Dg.marks.size() == 1 and Dg.marks[0]["kind"] == "beast:tiger" and int(Dg.marks[0]["beast"]) == tiger.id and is_equal_approx(Dg.weight(Dg.marks[0]), float(Dg.C["weights"]["struck"])), "a beast's blow marks the spot, of its kind and its beast")
	sim.blow_on_unit(tiger, u, 5.0)
	check(Dg.marks.size() == 1 and Dg.weight(Dg.marks[0]) > float(Dg.C["weights"]["struck"]) * 1.9, "a second blow nearby adds to the same mark")
	var w0: float = Dg.weight(Dg.marks[0])
	sim.time += float(Dg.C["half_days"]) * D.DAY_LEN
	check(absf(Dg.weight(Dg.marks[0]) - w0 * 0.5) < 1e-4, "a mark fades by half every half_days")
	Dg.clear()
	Dg.note("killed", spot, tiger)
	var far: Vector2 = spot + Vector2(2000, 0)
	var near_home: Vector2 = D.VILLAGE + Vector2(60, 0)
	check(Dg.risk_at(spot) >= float(Dg.C["weights"]["killed"]) - 1e-6 and Dg.risk_at(far) < Dg.risk_at(spot) * 0.5, "a death marks it more; the danger is mostly local")
	check(absf(Dg.risk_at(far) - Dg.risk_at(spot + Vector2(2600, 300))) < 1e-6 and Dg.risk_at(far) > 0.0 and (near_home.distance_to(spot) < Dg._reach("beast") or Dg.risk_at(near_home) == 0.0), "out in the wild a share of it counts everywhere (the kind of danger is learned); by the village it does not")
	# weighing: alone it is too dangerous; with company it is not
	var w = folk[1]
	w.pos = sim.dry_spot(D.VILLAGE)
	w.traits = [] # (no temperament: the bold risk more)
	u.pos = sim.dry_spot(D.VILLAGE + Vector2(-300, -300))
	for o in folk.slice(2): o.pos = sim.dry_spot(D.VILLAGE + Vector2(-300, -300))
	check(Dg.felt_at(spot, w) == 0.0 and sim.weigh.why_not(sim.weigh.plan(w, "", "explore"), spot) == "", "a family that hasn't heard of it doesn't fear the place (gossip.gd)")
	sim.gossip.tell(Dg.marks[0]["news"], sim.gossip.fam_id(w))
	var ctx: Dictionary = sim.weigh.plan(w, "", "explore")
	check(sim.weigh.why_not(ctx, spot) == "danger" and sim.weigh.penalty(ctx, spot) > 0.0, "alone, a scout won't go where someone was killed (%s: felt %.2f, keep %.2f, company %d, risk %.2f)" % [sim.weigh.why_not(ctx, spot), Dg.felt_at(spot, w, float(ctx.get("danger_keep", -1))), float(ctx.get("danger_keep", -1)), Dg.company(spot, w), Dg.risk_at(spot)])
	var gctx: Dictionary = sim.weigh.plan(w, "wood")
	check(sim.weigh.why_not(gctx, spot) == "" and sim.weigh.penalty(gctx, spot) > sim.weigh.penalty(gctx, sim.dry_spot(D.VILLAGE + Vector2(-500, 300))), "gathering the tribe needs is not refused there, only dearer")
	for o in folk.slice(2, 4): o.pos = sim.dry_spot(spot + Vector2(20 * folk.find(o), 10))
	check(sim.weigh.why_not(sim.weigh.plan(w, "", "explore"), spot) == "" and Dg.felt_at(spot, w) < Dg.risk_at(spot) * 0.5, "with others working there, it is gone to (company)")
	check(sim.weigh.refusal("danger").has("act"), "the refusal has its texts")
	# what is hidden is not known
	tiger.stalk_id = folk[2].id
	tiger.pounced = false
	tiger.hit_t = -100.0
	check(sim.hunt.hidden(tiger) and not sim.weigh.plan(w, "food").get("beasts", []).has(tiger.pos), "a stalker creeping up unseen is not in anyone's reckoning")
	# safety's price
	Dg.clear()
	check(is_equal_approx(Dg.coverage(), 1.0), "nothing remembered: full coverage")
	Dg.add("beast:tiger", D.VILLAGE + Vector2(200, 0), 2.0, tiger.id)
	sim.soc._cache_safety_t = -1e9
	check(Dg.coverage() < 1.0 and sim.soc.safety_coverage() <= Dg.coverage() + 1e-6, "danger round the village lowers safety coverage (%.2f)" % Dg.coverage())
	# the hunt
	tiger.stalk_id = -1
	tiger.pos = sim.dry_spot(D.VILLAGE + Vector2(400, 0))
	Dg.clear()
	check(Dg.cull().is_empty(), "a beast that has hurt nobody is left alone")
	Dg.add("beast:tiger", spot, float(Dg.C["max_w"]), tiger.id)
	tiger.stalk_id = folk[2].id
	check(Dg.cull().is_empty(), "nor is one creeping up unseen")
	tiger.stalk_id = -1
	var sent: Array = Dg.cull()
	var h: Dictionary = Dg.hunts.back() if not Dg.hunts.is_empty() else {}
	check(not sent.is_empty() and sent.all(func(o): return o.job.get("type", "") == "attack" and int(o.job.get("target_id", -1)) == tiger.id), "a man-eater is hunted down by a hunting party (%s)" % [h])
	check(sent.size() >= int(Dg.C["hunt"]["min_hands"]), "at least min_hands go (%d)" % sent.size())
	check(not h.is_empty() and float(h["worth"]) > float(h["cost"]) and sim.log_lines.any(func(l): return "man-eater" in String(l["text"])), "when the lives at stake outweigh the hands' time, and the chronicle tells it")
	check(Dg.cull().is_empty(), "a beast being fought gets no second squad")
	tiger.fleeing = true
	sim.tick(0.05)
	check(sent.all(func(o): return o.job.get("type", "") == "attack"), "the party follows it as it flees, rather than letting it go")
	tiger.fleeing = false
	check(Dg.summary()["marks"].size() == 1 and Dg.summary()["hunts"].size() == 1, "danger.summary() for a game master")
	sim.damage_pred(tiger, tiger.hp + 1.0, sent[0], false)
	check(Dg.hunted_slain == 1 and Dg.hunts.back()["slain"] and Dg.summary()["hunted_slain"] == 1, "a hunted beast slain is tallied")
	var tiger2 = sim.spawn_predator(sim.dry_spot(spot + Vector2(-200, 0)))
	var k0: int = Dg.summary()["beast_kills"]
	Dg.note("killed", spot, tiger2, folk[5])
	Dg.note("killed", spot, tiger2, folk[6])
	check(Dg.summary()["beast_kills"] == k0 + 2 and Dg.repeat_kills() >= 1, "kills are tallied by beast, and the kills after its first are repeats")
	# lasting habits: losses that are common talk build wariness; enough, and a habit takes hold for good
	Dg.clear()
	Dg.wariness = {} # (the losses above were known to all and counted)
	Dg.habits = {}
	check(Dg.wary("beast") == 0.0 and Dg.habits.is_empty(), "no losses, no wariness")
	Dg.add("beast:tiger", spot, 2.0, tiger2.id, [folk[0]])
	sim.gossip.news[Dg.marks.back()["news"]]["known"] = {} # (heard by nobody)
	Dg.wary_step()
	check(Dg.wary("beast") == 0.0, "a loss nobody has heard of builds no wariness")
	for o in sim.living(): sim.gossip.tell(Dg.marks.back()["news"], sim.gossip.fam_id(o))
	Dg.wary_step()
	check(is_equal_approx(Dg.wary("beast"), 2.0) and Dg.habits.is_empty(), "once it is common talk it counts (%.2f), not yet a habit" % Dg.wary("beast"))
	Dg.wary_step()
	check(is_equal_approx(Dg.wary("beast"), 2.0), "and counts once")
	sim.time += float(Dg.C["habits"]["half_days"]) * D.DAY_LEN
	check(is_equal_approx(Dg.wary("beast"), 1.0), "wariness fades by half every habits.half_days")
	Dg.add("beast:tiger", spot, 5.0, tiger2.id)
	Dg.wary_step()
	check(Dg.habits.has("never_walk_alone") and not Dg.habits.has("watchful_fields"), "past adopt_at the beasts' habit takes hold, and only theirs")
	Dg.clear()
	sim.time += 20.0 * float(Dg.C["habits"]["half_days"]) * D.DAY_LEN
	var wild: Vector2 = sim.dry_spot(D.VILLAGE + Vector2(float(Dg.C["wild_r"]) + 300.0, 0))
	check(Dg.marks.is_empty() and Dg.wary("beast") < 0.01 and Dg.any() and is_equal_approx(Dg.risk_at(wild), float(Dg.habit_def("never_walk_alone")["wild_floor"])) and Dg.risk_at(D.VILLAGE) == 0.0,
		"years later, nothing remembered, alone in the wild still counts some danger; at home none")
	check(Dg.felt_at(wild, folk[0]) > 0.0 and sim.weigh.penalty(sim.weigh.plan(folk[0], "wood"), wild) > sim.weigh.penalty(sim.weigh.plan(folk[0], "wood"), sim.dry_spot(D.VILLAGE + Vector2(120, 0))), "so the wild alone is dearer")
	Dg.adopt_habit("watchful_fields")
	check(is_equal_approx(Dg.coverage(), float(Dg.habit_def("watchful_fields")["cover_cap"])) and Dg.summary()["habits"].size() == 2, "the raids' habit keeps safety round the village from counting as covered")
	check(sim.evo.world_ctx()["traditions"].has(tr("Never Walk Alone")), "habits are told as the tribe's traditions")
	sim.dispose()
	# raids leave marks of the clan
	sim = _new_sim()
	var cid: String = sim.rivals.clans.keys()[0]
	var raider = sim.spawn_predator(D.VILLAGE + Vector2(300, 0))
	raider.clan = cid
	raider.kind = "warrior"
	var v = sim.living().filter(func(o): return o.role == "")[0]
	sim.blow_on_unit(raider, v, 3.0)
	check(sim.danger.marks.size() == 1 and sim.danger.marks[0]["kind"] == "raid:" + cid and int(sim.danger.marks[0]["beast"]) == -1, "a raider's blow marks the clan's danger")
	sim.dispose()

func test_conversation() -> void:
	print("\n== Conversations: people talk as they go about the day; news passes between the two alone ==")
	var sim = _new_sim()
	sim.predators.clear()
	sim.life.C = sim.life.C.duplicate(true) # (configs are shared and read-only)
	sim.life.C["conversation"]["start"] = 1000.0 # (everyone free falls into one at once)
	var G = sim.gossip
	var folk: Array = sim.living().filter(func(u): return u.role == "")
	for i in folk.size():
		folk[i].pos = sim.dry_spot(D.VILLAGE + Vector2(-900 + 400 * (i % 5), -900 + 400 * (i / 5))) # (all apart)
		folk[i].bonds.clear()
		sim.set_job(folk[i], {"type": "gather", "node_id": -1})
	var a = folk[0]
	var b = folk[1]
	var c = folk[2]
	var rival = folk[3]
	b.pos = a.pos + Vector2(30, 0)
	c.pos = a.pos + Vector2(0, 20)
	rival.pos = a.pos + Vector2(20, 20)
	sim.life.set_bond(a, rival, float(sim.life.C["bonds"]["rival_at"]) - 1.0)
	sim.life.set_bond(b, rival, float(sim.life.C["bonds"]["rival_at"]) - 1.0)
	sim.life.set_bond(c, rival, float(sim.life.C["bonds"]["rival_at"]) - 1.0)
	sim.life.set_bond(a, b, float(sim.life.C["bonds"]["close_at"]))
	sim.life._talks(sim.living(), 1.0)
	check(sim.life.talking(a) == b and sim.life.talking(b) == a, "two at work side by side fall into talk, a friend first")
	check(rival.talk_with == -1 or sim.life.talking(rival) != a, "nobody talks with a rival")
	check(a.job.get("type", "") == "gather" and b.job.get("type", "") == "gather", "their work goes on")
	check(G.setting(a, b) == "chat", "talking is the chat setting")
	# the private channel: news passes between the two talking, and nobody near overhears
	sim.life.C["conversation"]["start"] = 0.0
	var fa: int = G.fam_id(a)
	var id: String = G.next_id("test")
	G.post(id, "test", [], [fa], a.pos) # (only a's family knows)
	var heard := false
	for i in 40:
		G._private([id], 1.0)
		if G.knows(G.fam_id(b), id): heard = true
	check(heard, "what one of two talking knows passes to the other")
	check(not G.knows(G.fam_id(c), id), "one standing by overhears nothing of it")
	# it ends: in a bond or a quarrel, and they part
	var was: float = sim.life.bond(a, b)
	sim.time = a.talk_until + 0.1
	sim.life._talks(sim.living(), 1.0)
	check(a.talk_with == -1 and b.talk_with == -1, "when its time is up the talk ends")
	check(sim.life.bond(a, b) != was, "and it has left its mark on the bond (%.1f -> %.1f)" % [was, sim.life.bond(a, b)])
	# a pair that parts stops talking, without an outcome
	sim.life.C["conversation"]["start"] = 1000.0
	a.bonds.clear()
	b.bonds.clear()
	c.pos = sim.dry_spot(a.pos + Vector2(1500, 0))
	rival.pos = sim.dry_spot(a.pos + Vector2(0, 1500))
	sim.life._talks(sim.living(), 1.0)
	check(sim.life.talking(a) == b, "they talk again")
	var bond2: float = sim.life.bond(a, b)
	b.pos = a.pos + Vector2(float(sim.life.C["conversation"]["break_r"]) + 50.0, 0)
	sim.life._talks(sim.living(), 1.0)
	check(a.talk_with == -1 and b.talk_with == -1 and sim.life.bond(a, b) == bond2, "one walks off: the talk stops, nothing comes of it")
	# a sleeper, a fighter or someone indoors doesn't talk
	b.pos = a.pos + Vector2(30, 0)
	sim.set_job(b, {"type": "attack", "target": -1})
	sim.life._talks(sim.living(), 1.0)
	check(a.talk_with == -1 or sim.life.talking(a) != b, "nobody talks with one fighting")

func test_gossip() -> void:
	print("\n== Gossip: each family knows for itself; news passes when people meet, along their ties ==")
	var sim = _new_sim()
	sim.predators.clear()
	var G = sim.gossip
	var folk: Array = sim.living().filter(func(u): return u.role == "")
	for o in folk: sim.set_job(o, {"type": "move", "to": o.pos, "hold": true})
	for i in folk.size(): folk[i].pos = sim.dry_spot(D.VILLAGE + Vector2(-900 + 400 * (i % 5), -900 + 400 * (i / 5))) # (all apart)
	var a = folk[0]
	var b = folk[1]
	var c = folk[2]
	var far = folk[3]
	b.pos = a.pos + Vector2(40, 0)
	c.pos = a.pos + Vector2(0, 600)
	var tiger = sim.spawn_predator(sim.dry_spot(a.pos + Vector2(300, 300)))
	sim.blow_on_unit(tiger, a, 2.0)
	var id: String = sim.danger.marks[0]["news"]
	check(id != "" and G.knows(G.fam_id(a), id) and G.knows(G.fam_id(b), id), "the family of the one struck and of those who saw it know at once")
	check(not G.knows(G.fam_id(c), id) and not G.knows(G.fam_id(far), id), "those far off don't")
	check(G.share(id) < float(G.C["common_at"]) and not G.common(id), "it is not yet common talk (%.2f)" % G.share(id))
	# trust and the setting
	for o in [a, b, c]: o.bonds.clear()
	c.pos = b.pos + Vector2(30, 0)
	sim.life.set_bond(b, c, 0.0)
	var stranger: float = G.rate(c, b)
	sim.life.set_bond(b, c, float(sim.life.C["bonds"]["close_at"]))
	var close: float = G.rate(c, b)
	sim.life.set_bond(b, c, float(sim.life.C["bonds"]["rival_at"]))
	check(close > stranger * 2.0 and stranger > 0.0 and G.rate(c, b) == 0.0, "a close friend is trusted wholly, a stranger some, a rival not at all (%.3f %.3f)" % [close, stranger])
	check(is_equal_approx(G.weight(c, b), 0.0) and G.setting(c, b) == "near", "ideas pass by the same rule: a rival teaches nothing")
	sim.life.set_bond(b, c, 0.0)
	check(is_equal_approx(G.weight(c, b), 1.0), "and strangers side by side are the measure (weight 1)")
	sim.set_job(c, {"type": "life", "with": b.id, "to": c.pos})
	check(G.setting(c, b) == "chat" and G.rate(c, b) > stranger * 5.0, "talking with each other passes news fastest")
	sim.set_job(c, {"type": "move", "to": c.pos, "hold": true})
	# news passes when people meet: a rival never hears it, a friend soon
	a.pos = sim.dry_spot(a.pos + Vector2(-700, 0)) # (only b, who knows, is near c)
	sim.life.set_bond(b, c, float(sim.life.C["bonds"]["rival_at"]))
	for i in 120: G.update(1.0)
	check(not G.knows(G.fam_id(c), id), "a rival standing by for two minutes hears nothing")
	sim.life.set_bond(b, c, float(sim.life.C["bonds"]["close_at"]))
	var secs := 0
	while not G.knows(G.fam_id(c), id) and secs < 300:
		G.update(1.0)
		secs += 1
	check(G.knows(G.fam_id(c), id) and not G.knows(G.fam_id(far), id), "a close friend near them hears it (in %d s); one far off still doesn't" % secs)
	# common talk: what the tribe decides together
	sim.danger.add("beast:tiger", a.pos, float(sim.danger.C["max_w"]), tiger.id, [a])
	var hid: String = sim.danger.marks.back()["news"]
	check(sim.danger.of_beast(tiger.id, -1) < sim.danger.of_beast(tiger.id), "only what is common talk counts for the tribe")
	for o in sim.living(): G.tell(hid, G.fam_id(o))
	check(G.common(hid) and is_equal_approx(G.share(hid), 1.0), "told to every family, it is common talk")
	# a branch takes what the house knew
	var m = folk[4]
	sim.fam.join(m, sim.fam.of(a))
	var branch = sim.fam.split(m, false)
	check(branch.id != G.fam_id(a) and G.knows(branch.id, id), "a branch family takes what the house it left knew")
	var sm: Dictionary = G.summary()
	check(sm["news"].has(id) and sm["news"][id].has("share") and sim.danger.summary()["marks"][0].has("heard"), "gossip.summary() and danger.summary() tell who has heard what")
	check(G.spread_stats()["common"] >= 1 and G.spread_log.back()["secs"] >= 0.0, "news that became common talk is logged with how long it took")
	# fame: a deed makes a good name among those who hear of it, a quarrel ill fame
	var hero = folk[6]
	var fan = folk[7]
	var stranger2 = folk[8]
	for o in [hero, fan, stranger2]: o.bonds.clear()
	fan.pos = hero.pos + Vector2(30, 0)
	stranger2.pos = sim.dry_spot(hero.pos + Vector2(1500, 0))
	var before: float = sim.life.bond(fan, hero)
	sim.ranks.deed(hero, "slay_tiger")
	var fid: String = G.news.keys().back()
	check(G.news[fid]["kind"] == "deed" and sim.life.bond(fan, hero) > before and sim.life.bond(stranger2, hero) == 0.0,
		"a deed seen makes the doer better thought of at once (%.1f -> %.1f); one far off hasn't heard" % [before, sim.life.bond(fan, hero)])
	G.tell(fid, G.fam_id(stranger2))
	check(is_equal_approx(sim.life.bond(stranger2, hero), float(G.C["fame"]["deeds"]["slay_tiger"])), "hearing of it later does the same, once")
	G.tell(fid, G.fam_id(stranger2))
	check(is_equal_approx(sim.life.bond(stranger2, hero), float(G.C["fame"]["deeds"]["slay_tiger"])), "and only once")
	G.quarrel(hero, fan)
	var qid: String = G.news.keys().back()
	G.tell(qid, G.fam_id(stranger2))
	check(G.news[qid]["kind"] == "quarrel" and sim.life.bond(stranger2, hero) < float(G.C["fame"]["deeds"]["slay_tiger"]) and sim.life.bond(stranger2, fan) < 0.0, "a quarrel heard of cools the hearer toward both")
	check(not sim.log_lines.any(func(l): return "have quarrelled" in String(l["text"]) and tr(stranger2.name) in String(l["text"])), "hearsay is no quarrel of one's own")
	var fa_at := float(sim.life.C["bonds"]["friend_at"])
	var fs2: int = G.fam_id(stranger2)
	for i in 20:
		G.fame([hero], 5.0, hero.pos, "deed")
		G.tell(G.news.keys().back(), fs2)
	check(sim.life.bond(stranger2, hero) < fa_at, "hearsay alone makes nobody a friend (%.1f < %.0f)" % [sim.life.bond(stranger2, hero), fa_at])
	sim.life.set_bond(stranger2, hero, fa_at + 10.0)
	G.fame([hero], 5.0, hero.pos, "deed")
	G.tell(G.news.keys().back(), fs2)
	check(is_equal_approx(sim.life.bond(stranger2, hero), fa_at + 10.0), "nor deepens a friendship")
	for i in 40:
		G.quarrel(hero, fan)
		G.tell(G.news.keys().back(), fs2)
	check(sim.life.bond(stranger2, fan) > float(sim.life.C["bonds"]["rival_at"]), "nor makes a rival of one only heard of")
	sim.time += (float(G.C["fame"]["days"]) + 0.1) * D.DAY_LEN
	G.update(1.0)
	check(not G.news.has(fid) and not G.news.has(qid), "fame is forgotten after fame.days")
	# forgetting goes with the danger
	G.post("test:1", "test", [a])
	sim.danger.clear()
	G.forget("test:1")
	check(G.news.is_empty(), "news lasts as long as what it tells")
	check(G.spread_log.back()["secs"] < 0.0 and G.spread_stats()["never"] > 0.0, "news forgotten before it was common talk is logged as never")
	sim.dispose()

func test_spare_hands() -> void:
	print("\n== Chores go to the idle, an idle act included ==")
	var sim = _new_sim()
	var folk: Array = sim.living().filter(func(o): return o.role == "" and o.title == "")
	for o in folk: sim.set_job(o, {"type": "build", "struct_id": -1})
	var near = folk[0]
	var far = folk[1]
	near.pos = D.VILLAGE + Vector2(10, 0)
	far.pos = D.VILLAGE + Vector2(200, 0)
	sim.set_job(near, {"type": "gather", "res": "wood", "dropoff": -1})
	sim.set_job(far, {"type": "life", "act": "fire"})
	check(sim.spare_hand(far) == 0 and sim.spare_hand(near) == 1 and sim.spare_hand(folk[2]) == -1, "an idle act is spare, gathering less so, building not at all")
	sim.oxen = 2
	sim.add_structure("aurochs_pen", D.VILLAGE + Vector2(-150, 120), true)
	sim._send_herder()
	check(far.job.get("type", "") == "tend", "the herder is the one at an idle act, not the nearer gatherer (%s)" % far.job.get("type", ""))

## A game as the player gets it: every system on (hardships, festivals, crisis, director,
## everyday life), on the default map and on a random one, ticked for days while the world's
## invariants (sim.check_invariants) are checked. Catches what tests with features off miss.
func _game_sim():
	var sim = Sim.new()
	sim.new_game()
	return sim

func _smoke(sim, days: float) -> Array:
	var bad: Array = []
	var t := 0.0
	while t < days * D.DAY_LEN and bad.is_empty():
		_run(sim, 5.0)
		if sim.crisis.active(): sim.crisis.end()
		t += 5.0
		for b in sim.check_invariants(): bad.append("day %d: %s" % [sim.day(), b])
	return bad

## The lists the tick shares (living, our buildings, settlements, the beds) must never hand out a
## stale answer: each is made again the moment what it was made from changes.
func test_tick_caches() -> void:
	print("\n== The tick's shared lists stay exact ==")
	var sim = _new_sim()
	for p in sim.predators: p.fled = true
	var before: int = sim.living().size()
	sim.tick(0.05)
	sim.hold_lists() # (as world_view does around a frame's drawing: the same lists, made once)
	check(is_same(sim.living(), sim.living()) and is_same(sim.settlements(), sim.settlements()) and is_same(sim.our_built(), sim.our_built()), "held (as in a tick), the lists are made once and the same list is handed out")
	sim.release_lists()
	check(not is_same(sim.living(), sim.living()), "and outside a tick or a hold, they are made afresh (a test may have changed things)")
	var victim = sim.living()[3]
	sim.kill_unit(victim, null)
	check(sim.living().size() == before - 1 and not victim in sim.living(), "someone dying mid-tick is gone from the list at once")
	var leaver = sim.living()[4]
	sim.hold_lists() # (as in a tick: the list is kept until something changes it)
	var n_held: int = sim.living().size()
	leaver.job = {"type": "depart", "to": leaver.pos}
	leaver.job_t = sim.time
	sim.life.do_depart(leaver, leaver.job, 0.05)
	check(leaver.gone and sim.living().size() == n_held - 1 and not leaver in sim.living(), "a family that leaves mid-tick is gone from the list at once")
	sim.release_lists()
	sim.tick(0.05)
	var st = sim.add_structure("bonfire", sim.dry_spot(D.VILLAGE + Vector2(-40, 25)))
	sim.complete_structure(st, null)
	check(st in sim.built_of("bonfire") and st in sim.our_built(), "a building finished mid-tick is in the lists at once")
	check(sim.pop_cap() == sim.our_built().map(func(o): return int(D.STRUCTURES[o.type].get("cap", 0))).reduce(func(a, b): return a + b, 0), "the beds count what stands")
	sim.demolish(st.id)
	check(not st in sim.our_built(), "and one pulled down is gone at once")
	# the warmth grid is keyed to the building index: a fire raised later in the same tick warms at once
	var by_fire = sim.living()[0]
	by_fire.pos = sim.dry_spot(D.VILLAGE + Vector2(600, 600))
	by_fire.inside = -1
	by_fire.sleeping = false
	by_fire.bed_id = -1
	sim.hold_lists()
	sim.near_warmth(by_fire) # (fills the grid for this held tick, as a rule early in the tick would)
	var late_fire = sim.add_structure("bonfire", by_fire.pos)
	sim.complete_structure(late_fire, null)
	check(sim.near_warmth(by_fire), "a fire raised later in the same tick warms at once")
	sim.release_lists()
	# a settlement stands the moment its contract is done
	var c := E.Contract.new()
	c.id = sim.uid()
	c.kind = "settle"
	c.status = "running"
	c.site = sim.dry_spot(D.VILLAGE + Vector2(700, -160))
	sim.contracts.list.append(c)
	check(not c.site in sim.settlements(), "an unfinished settlement is not one of ours")
	c.status = "done"
	sim.sites_changed()
	check(c.site in sim.settlements(), "and is, as soon as it is done")
	# who lives where, and which buildings belong there, are exact after a move
	var mover = sim.living().filter(func(u): return u.home == D.VILLAGE and u.role == "" and u.title == "")[0]
	check(mover in sim.people_of(D.VILLAGE), "someone lives in the village")
	mover.home = c.site
	sim.homes_changed()
	check(not mover in sim.people_of(D.VILLAGE) and mover in sim.people_of(c.site), "and after moving, live in the new settlement")
	var hut = sim.add_structure("hut", sim.dry_spot(c.site + Vector2(30, 20)))
	sim.complete_structure(hut, null)
	check(hut in sim.buildings_of(c.site) and not hut in sim.buildings_of(D.VILLAGE), "a building raised there belongs to it")
	# the beds: what pick_bed and wake keep up agrees with a fresh count
	var sleepers: Array = sim.living().slice(0, 6)
	for u in sleepers: sim.pick_bed(u)
	var counted := {}
	for u in sim.living():
		if u.bed_id >= 0: counted[u.bed_id] = int(counted.get(u.bed_id, 0)) + 1
	var taken: Dictionary = sim.beds_taken()
	check(counted.size() == taken.size() and counted.keys().all(func(k): return int(taken.get(k, 0)) == int(counted[k])), "the beds taken match a fresh count (%s)" % str(counted))
	sim.wake(sleepers[0])
	check(int(sim.beds_taken().get(sleepers[0].bed_id, 0)) == int(counted.get(sleepers[0].bed_id, 0)) - 1 or sleepers[0].bed_id < 0, "someone waking frees their bed")
	check(sim.check_invariants().is_empty(), "invariants hold: %s" % str(sim.check_invariants()))
	sim.dispose()

## The same seed must play the same game, twice, with every system on and the tick's lists
## shared: a list made once a tick that is read stale would show up here as a different game.
func test_determinism() -> void:
	print("\n== The same seed plays the same game ==")
	var games: Array = []
	for run in 2:
		seed(4242)
		var sim = Sim.new()
		sim.new_game()
		for k in 2400: # (two days)
			sim.tick(0.05)
			if sim.paused:
				if sim.pending_event != "": sim.resolve_event(sim.pending_event, 0)
				sim.paused = false
		games.append(_fp(sim))
		sim.dispose()
	check(games[0] == games[1], "two runs of the same seed are the same game (%s)" % games[0].substr(0, 12))
	seed(4242)
	var sim = Sim.new()
	sim.new_game()
	for k in 2400:
		sim.tick(0.05)
		if sim.paused:
			if sim.pending_event != "": sim.resolve_event(sim.pending_event, 0)
			sim.paused = false
	check(_fp(sim) == games[0], "and a third, in another sim, agrees too")
	sim.dispose()

func test_turn_threads() -> void:
	print("\n== The turn's parallel phases: the same game on any number of threads (docs/turn_model.md) ==")
	var games: Array = []
	var sims: Array = []
	for t in [1, 4]:
		var sim = Bench.prepare(150) # (three chunks of people: the work really is spread)
		sim._cache_turn.set_threads(t, true)
		for k in 300: Bench.ticks(sim, 0.05)
		if t > 1: check(sim._cache_turn._cache_workers.size() == t - 1, "%d threads ran the phases (%d workers beside the main thread)" % [t, sim._cache_turn._cache_workers.size()])
		games.append(_fp(sim))
		sims.append(sim)
	check(games[0] == games[1], "one thread and four play the same game, to the last bit (%s)" % games[0].substr(0, 12))
	var sim = sims[1]
	var ph: Dictionary = sim._warmth_phase()
	var agree := true
	var n := 0
	for i in sim.units.size():
		var u = sim.units[i]
		if u.dead: continue
		n += 1
		var w: bool = sim.in_hut(u) or (not sim.out_of_fuel() and ph["warm"][i] == 1)
		if w != sim.near_warmth(u): agree = false
	check(agree and n >= 150, "the warmth phase says what near_warmth() says, for each of %d people" % n)
	# the workers started and stopped again and again, at every count (their start once raced)
	var same_warm := true
	var ref_warm: PackedByteArray = sim._warmth_phase()["warm"]
	for k in 60:
		sim._cache_turn.set_threads(2 + k % 7, true)
		if sim._warmth_phase()["warm"] != ref_warm: same_warm = false
	check(same_warm, "workers started and stopped 60 times at 2 to 8 threads give the same answers, and nothing breaks")
	var turn = sim._cache_turn
	for sm in sims: sm.dispose()
	check(turn._cache_workers.is_empty(), "dispose() stops the worker threads")
	# the bonds' pair search as a kernel: the same pairs as looking one worker at a time
	var town = Bench.prepare(300)
	town.turn().set_threads(4, true)
	town._cache_in_tick = true # (as in the bonds' pass: the grid of the tick)
	var workers: Array = town.living().filter(func(u): return u.role != "child")
	var working := {}
	for u in workers: working[u.id] = true
	var fast: Array = town.life.pairs_of(workers, 150.0, working, 8)
	var slow: Array = town.life.pairs_of(workers, 150.0, working, 8, true)
	var same := fast.size() == slow.size()
	var pairs := 0
	for i in mini(fast.size(), slow.size()):
		if fast[i] != slow[i]: same = false
		pairs += slow[i].size()
	check(same and pairs > 500, "the bonds kernel on 4 threads finds the same partners, in the same order, for each of %d workers (%d pairs)" % [workers.size(), pairs])
	# the pass's inline apply against add_bond(): the same bonds and company, clamps and thresholds
	# crossed (a big step: many reach a friendship, some the ±100 bound)
	var b: Dictionary = town.life.C["bonds"]
	var alive: Array = town.living()
	for k in alive.size(): # (a spread of old bonds, some rivals: every branch is taken)
		var u = alive[k]
		for o in slow[k % slow.size()] if k < slow.size() else []: town.life.set_bond(u, o, float((u.id * 7 + o.id * 3) % 140 - 60))
	var saved := {}
	for u in alive: saved[u.id] = [u.bonds.duplicate(), u.company]
	for step in [1.0, 40.0]:
		for u in alive:
			u.bonds = saved[u.id][0].duplicate()
			u.company = 0
		for wi in workers.size(): # (the reference: the pass as written before, one call per pair)
			var a = workers[wi]
			for o in slow[wi]:
				var v: float = town.life.bond(a, o)
				if v >= float(b["friend_at"]) or town.life.kin(a, o):
					a.company += 1
					o.company += 1
				elif v <= float(b["rival_at"]):
					a.company -= 10
					o.company -= 10
				var gain := 0.0
				if a.job.get("type", "") == o.job.get("type", ""): gain = float(b["work"])
				if a.job.get("type", "") == "attack" and a.job.get("target_id", -1) == o.job.get("target_id", -2): gain = float(b["fight"])
				if a.doing == "dance" and o.doing == "dance": gain = float(b["festival"])
				if gain > 0.0: town.life.add_bond(a, o, gain * step)
		var ref := {}
		for u in alive: ref[u.id] = [u.bonds.duplicate(), u.company]
		for u in alive:
			u.bonds = saved[u.id][0].duplicate()
			u.company = 0
		town.life._apply_pairs(workers, slow, b, step)
		var differ := 0
		for u in alive:
			if u.bonds != ref[u.id][0] or u.company != ref[u.id][1]: differ += 1
		check(differ == 0, "the bonds' pass gives what add_bond() gives, a step of %.0f (%d people differ)" % [step, differ])
	town._cache_in_tick = false
	town.dispose()

func test_people_memo() -> void:
	print("\n== Who is at what, kept for the tick: the same as counting afresh ==")
	var sim = Bench.prepare(300)
	sim.soc._cache_memo_check = true
	sim._cache_slot_check = true # (the places held at nodes, kept as jobs change: compared against the scan they replace)
	for k in 400: Bench.ticks(sim, 0.05)
	var hits: int = sim.soc._cache_memo_hits
	check(hits >= 50, "a town of 300 asks again within a tick (%d answers kept)" % hits)
	check(sim.soc._cache_memo_wrong == 0, "and every kept answer equals a fresh count (%d differed)" % sim.soc._cache_memo_wrong)
	check(sim._cache_slot_hits > 0, "gatherers take nodes often enough to ask the kept places (%d asked)" % sim._cache_slot_hits)
	check(sim._cache_slot_wrong == 0, "and every kept place equals the scan it replaces (%d differed)" % sim._cache_slot_wrong)
	sim.dispose()

## Every script of the game compiles: a parse error in one the suite only preloads (main.gd,
## the HUD, the world view: headless tests never run them) is printed but stops nothing,
## so it is looked for here (a script that failed to compile can't be instantiated).
func test_scripts_compile() -> void:
	print("\n== Every script of the game compiles ==")
	var bad: Array = []
	var n := 0
	for dir in ["res://scripts", "res://scripts/turn", "res://scenarios", "res://tools"]:
		for f in DirAccess.get_files_at(dir):
			if not f.ends_with(".gd"): continue
			var scr: Script = load(dir.path_join(f))
			n += 1
			if scr == null or not scr.can_instantiate(): bad.append(dir.path_join(f))
	check(n > 50 and bad.is_empty(), "the %d scripts compile %s" % [n, str(bad)])

## A fingerprint of the whole simulation (its saved state, hashed).
func _fp(sim) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	var enc: Dictionary = SaveGame.encode(sim)
	enc.get("inv", {}).erase("_fx")
	enc.get("inv", {}).erase("_fx_sig")
	ctx.update(var_to_bytes(enc))
	return ctx.finish().hex_encode()

func test_smoke() -> void:
	print("\n== Smoke: a whole game with every system on ==")
	var sim = _game_sim()
	check(sim.check_invariants().is_empty(), "a new game breaks no invariant (%s)" % str(sim.check_invariants()))
	var u = sim.living()[0]
	u.title = "Steward"
	sim.stock["wood"] = -5.0
	u.job = {"type": "gahter"}
	check(sim.check_invariants().size() == 3, "the checker catches a false title, a debt and an unknown job (%s)" % str(sim.check_invariants()))
	sim = _game_sim()
	sim.soc._cache_memo_check = true # (who is at what, kept from change to change: checked against a fresh count at every question)
	var bad := _smoke(sim, 4.0)
	check(bad.is_empty(), "4 days on the default map break no invariant %s" % str(bad))
	check(sim.soc._cache_memo_hits > 100 and sim.soc._cache_memo_wrong == 0, "the hands kept from change to change always equal a fresh count (%d asked, %d differed)" % [sim.soc._cache_memo_hits, sim.soc._cache_memo_wrong])
	check(sim.living().size() > 0, "the tribe lives through 4 days")
	MapGen.generate("standard", 4, 269472)
	sim = _game_sim()
	bad = _smoke(sim, 3.0)
	check(bad.is_empty(), "3 days on a random map break no invariant %s" % str(bad))
	Scenarios.apply("the_ford")
	sim = _game_sim()
	sim.set_storyteller(false)
	bad = _smoke(sim, 4.0)
	check(bad.is_empty(), "4 days with the storyteller off break no invariant %s" % str(bad))
	check(sim.living().size() > 0, "and the tribe lives through them")

## The storyteller switch (vision_plan.md 0.5): off, the society runs alone.
func test_storyteller() -> void:
	print("\n== The storyteller switch ==")
	var sim = _game_sim()
	check(sim.storyteller and sim.crisis.on and sim.director.on and sim.challenges.on, "a game starts with the storyteller on")
	check(sim.contracts.kind_allowed("war") and sim.contracts.kind_allowed("research"), "and every contract kind offered")
	sim.set_storyteller(false)
	check(not sim.crisis.on and not sim.director.on and not sim.challenges.on and not sim.ranks.gates, "off: no emergency mode, director, challenges or rank gates")
	check(not sim.contracts.kind_allowed("war") and not sim.contracts.kind_allowed("research") and sim.contracts.kind_allowed("settle") and sim.contracts.kind_allowed("seek"), "the storyteller's contract kinds are not offered, the society's are")
	var lead = sim.living().filter(func(u): return u.role == "")[0]
	var r: Dictionary = sim.contracts.seal(lead, "research")
	check(not r["ok"] and r["contract"] == null, "a game master can't seal a research contract either (%s)" % str(r["notes"]))
	check(not sim.crisis.start("attack", lead.pos, [lead]), "no crisis starts")
	sim.story.triggers = [{"when": {"time": 0.0}, "do": [{"log": "scripted"}]}]
	sim.story.fired = {}
	for i in 40: sim.tick(0.05)
	check(sim.story.fired.is_empty(), "the scenario's script doesn't run")
	sim.legacy.check_t = 0.0
	sim.legacy.update(0.05)
	check(sim.legacy.pending == "", "no victory path is checked")
	var data: Dictionary = SaveGame.encode(sim)
	var sim2 = _game_sim()
	SaveGame.decode_into(sim2, data)
	check(not sim2.storyteller and not sim2.crisis.on and not sim2.director.on, "the switch is saved with the game")
	sim.set_storyteller(true)
	check(sim.storyteller and sim.crisis.on and sim.director.on and sim.challenges.on and sim.ranks.gates, "and turns back on")

## Rival villages grow with their clan (rivals.json growth): homes for its people, its era's
## buildings, walls round the homes, the era's style.
func test_rival_growth() -> void:
	print("\n== Rival villages grow ==")
	var sim = _new_sim()
	var R = sim.rivals
	var G: Dictionary = R.C["growth"]
	for cid in R.clans:
		var cl: Dictionary = R.clans[cid]
		var own: Array = sim.structures.filter(func(s): return s.owner == "rival:" + cid)
		var homes: int = own.filter(func(s): return s.type in ["hut", "large_hut"]).size()
		check(homes >= ceili(cl["pop"] / float(G["people_per_home"])), "%s start with a home for every %d people (%d homes, %d people)" % [cid, int(G["people_per_home"]), homes, cl["pop"]])
		check(own.all(func(s): return not D.is_water(s.pos)), "%s build on dry land" % cid)
		if cl["culture"] == "martial":
			var wall: Array = own.filter(func(s): return s.type == "palisade")
			var outline := Geometry2D.convex_hull(PackedVector2Array(wall.map(func(s): return s.a)))
			var homes_in: bool = own.filter(func(s): return s.type in ["hut", "large_hut"]).all(func(s): return Geometry2D.is_point_in_polygon(s.pos, outline))
			check(wall.size() >= 8 and wall.all(func(s): return s.built and s.a != s.b) and wall.filter(func(s): return s.gate).size() >= 2 and homes_in, "%s's palisade encloses its homes, with gates (%d pieces)" % [cid, wall.size()])
	var id: String = R.clans.keys()[0]
	var c: Dictionary = R.clans[id]
	var n0: int = sim.structures.filter(func(s): return s.owner == "rival:" + id).size()
	c["pop"] = 24
	c["met"] = true
	c["era"] = 1
	R.set_era(id, 2)
	check(int(c["era"]) == 2 and sim.structures.filter(func(s): return s.owner == "rival:" + id).all(func(s): return s.style == 2), "a clan entering an era restyles its village")
	check(sim.log_lines[0]["text"].contains(sim.tr(c["name"])), "a met clan's new era is told")
	for i in 20: R.develop(c, D.DAY_LEN * float(G["every_days"]))
	var mine: Array = sim.structures.filter(func(s): return s.owner == "rival:" + id)
	check(mine.size() > n0 + 4, "the village grows with its people (%d -> %d buildings)" % [n0, mine.size()])
	check(mine.any(func(s): return s.type == "farm_plot") and mine.any(func(s): return s.type == "granary"), "the second era brings fields and a granary")
	var fields: Array = mine.filter(func(s): return s.type == "farm_plot")
	var homes_far: float = mine.filter(func(s): return s.type in ["hut", "large_hut"]).map(func(s): return s.pos.distance_to(c["pos"])).max()
	check(fields.all(func(s): return s.pos.distance_to(c["pos"]) > homes_far), "fields lie beyond the homes")
	sim.story.run([{"clan_era": 3}], null, {"clan": id})
	for i in 6: R.develop(c, D.DAY_LEN * float(G["every_days"]))
	mine = sim.structures.filter(func(s): return s.owner == "rival:" + id)
	check(int(c["era"]) == 3 and mine.any(func(s): return s.type == "smelter"), "a game master's clan_era moves the clan on; the bronze era brings a smelter")
	if c["culture"] == "martial": check(mine.any(func(s): return s.type == "stone_wall") and not mine.any(func(s): return s.type == "palisade"), "a stone wall replaces the palisade")
	check(sim.check_invariants().is_empty(), "invariants hold (%s)" % str(sim.check_invariants()))
	# a clan's era is that of the methods it knows (its society, not the calendar)
	var c2: Dictionary = R.clans[R.clans.keys()[1]]
	c2["soc"]["methods"] = {}
	R.set_era(c2["id"], 1)
	var e0 := int(c2["era"])
	sim.time = D.DAY_LEN * 60.0
	for i in 3: R.develop(c2, D.DAY_LEN * float(G["every_days"]))
	check(int(c2["era"]) == e0, "time alone moves no clan on")
	c2["soc"]["methods"]["bronze"] = true
	for i in 3: R.develop(c2, D.DAY_LEN * float(G["every_days"]))
	check(int(c2["era"]) == 3 and e0 < 3, "a clan that knows bronze is in the bronze era")
	# its society: the model's day on its own land (vision_plan phase 3)
	var c3: Dictionary = R.clans[R.clans.keys()[2]]
	var so: Dictionary = c3["soc"]
	check(float(so["land_k"]) > 0.0 and so.has("methods"), "each clan's land is surveyed (land x%.2f)" % float(so["land_k"]))
	var p0 := int(c3["pop"])
	so["stores"] = 2000.0
	for d in 6:
		so["day"] = -1
		sim.time = D.DAY_LEN * (61.0 + d)
		R._society_day(c3)
	check(int(c3["pop"]) > p0 and float(so["made"]) > 0.0, "a fed clan grows (%d -> %d people)" % [p0, int(c3["pop"])])
	so["stores"] = 0.0
	so["n"] = 400.0
	c3["pop"] = 400
	so["pop"] = 400
	so["day"] = -1
	R._society_day(c3)
	check(int(c3["pop"]) < 400, "a clan past what its land feeds goes hungry and shrinks (%d)" % int(c3["pop"]))
	var ins0: float = float(so["insight"].values().reduce(func(a, b): return a + b, 0.0)) if not so["insight"].is_empty() else 0.0
	so["day"] = -1
	R._society_day(c3)
	check(float(so["insight"].values().reduce(func(a, b): return a + b, 0.0)) > ins0, "a clan learns by practice, as we do")
	# trade when prices differ: a clan short of what it wants pays more for it
	so["short"] = {}
	var g0: float = R.trade_gain(c3)
	so["short"][str(R.C["traders"]["serves"].get(str(c3["wants"]), "food"))] = 0.9
	check(R.trade_gain(c3) > g0 * 1.5, "a clan short of what it wants gains more from a trade (%.2f -> %.2f)" % [g0, R.trade_gain(c3)])
	var ss: Dictionary = R.society_summary(c3["id"])
	check(ss.has("people") and ss.has("level") and ss.has("short") and ss.has("raid"), "a game master reads a clan's society (%s)" % str(ss.keys()))

## A feud can end with one side gone: a clan beaten at home may be taken into the tribe
## (submit dilemma, story action absorb), and at the last stand we may bow to our enemies.
func test_absorb_clan() -> void:
	print("\n== One side is taken in ==")
	var sim = _new_sim()
	var R = sim.rivals
	var id: String = "ochre"
	var c: Dictionary = R.clans[id]
	c["met"] = true
	c["pop"] = 12
	var pop0: int = sim.living().size()
	var opts: Array = sim.DILEMMAS["submit"]["options"]
	var take: Array = opts.filter(func(o): return o["label"] == "Take them into the tribe")
	check(take.size() == 1, "after the battle we may take them into the tribe")
	sim.story.run(take[0]["do"], null, {"clan": id})
	var n: int = roundi(12 * float(R.C["absorb"]["share"]))
	check(sim.living().size() == pop0 + n, "their people join us as families (%d -> %d)" % [pop0, sim.living().size()])
	check(R.gone(id) and not c["met"] and R.at_peace(id), "the clan is gone")
	check(not sim.structures.any(func(s): return s.owner == "rival:" + id), "its village is left and pulled down")
	check(sim.predators.filter(func(p): return p.clan == id and not p.fled).is_empty(), "its people leave the map")
	check(not R.summary().any(func(e): return e["clan"] == sim.tr(c["name"])), "a gone clan is no longer among the clans we know")
	check(R.absorb(id) == 0, "a gone clan can't be taken in twice")
	c["raid_t"] = 0.0
	c["relation"] = -100.0
	for i in 200: sim.tick(0.05)
	check(not sim.predators.any(func(p): return p.clan == id and not p.fled) and not sim.structures.any(func(s): return s.owner == "rival:" + id), "a gone clan neither raids nor builds again")
	check(sim.check_invariants().is_empty(), "invariants hold (%s)" % str(sim.check_invariants()))
	# the other way round: at the last stand we may bow to the clan that beat us
	var h: Dictionary = R.clans["heron"]
	h["met"] = true
	h["relation"] = -90.0
	check(sim.legacy.conqueror() == "heron", "the most hostile clan we know could take us in as conquerors")
	sim.legacy.merge(sim.legacy.conqueror())
	check(sim.legacy.pending == "merged" and sim.legacy.merged_with == "heron", "bowing to them ends the chronicle as one fire among many")

func test_threat_sizing() -> void:
	print("\n== The tribe sizes up a threat ==")
	var sim = _new_sim()
	for p in sim.predators: p.fled = true # (only the beasts of this test)
	for u in sim.living():
		if u.role == "": sim.set_job(u, {})
	sim.time = D.DAY_LEN * 0.2
	var at := D.VILLAGE + Vector2(360, 0)
	var pack: Array = []
	for i in 4:
		var w = sim.spawn_predator(at + Vector2(i * 15, 0), D.VILLAGE)
		w.kind = "wolf"; w.hp = 28.0; w.max_hp = 28.0; w.atk = 3.5; w.def = 1.0
		pack.append(w)
	var tiger = sim.spawn_predator(at + Vector2(0, 260), D.VILLAGE)
	check(sim.threat.group_of(pack[0]).size() == 4, "wolves close together are met as one pack")
	check(sim.threat.group_of(tiger).size() == 1, "a saber-tooth beside the pack is its own threat")
	tiger.fled = true
	var pool: Array = sim.living().filter(func(u): return sim.threat.able(u))
	var best = pool[0]
	for u in pool:
		if sim.threat.score(u, pack) > sim.threat.score(best, pack): best = u
	var squad: Array = sim.threat.squad(pack, pool)
	check(squad.size() >= 2 and squad.size() <= 3, "a pack of four wolves takes a couple of hands, not the tribe (%d of %d)" % [squad.size(), pool.size()])
	check(squad.has(best), "the best fighter among them is sent (%s)" % best.name)
	var weak = pool[0]
	for u in pool:
		if sim.threat.score(u, pack) < sim.threat.score(weak, pack): weak = u
	check(not squad.has(weak), "the weakest stays at their work")
	# a war band is a bigger problem than a pack, a lone beast a smaller one
	var band: Array = []
	for i in 6:
		var w = sim.spawn_predator(at + Vector2(0, -120 - i * 15), D.VILLAGE)
		w.kind = "warrior"; w.clan = "ochre"; w.hp = 42.0; w.max_hp = 42.0; w.atk = 5.5; w.def = 2.5
		band.append(w)
	var band_squad: Array = sim.threat.squad(band, pool)
	check(band_squad.size() > squad.size(), "a war band of six takes more hands than a wolf pack (%d to %d)" % [band_squad.size(), squad.size()])
	var lone: Array = [sim.spawn_predator(at + Vector2(0, 500), D.VILLAGE)]
	check(sim.threat.squad(lone, pool).size() < squad.size(), "one beast takes fewer (tiger)")
	# the War Chief sends by it: the pack is met, and nobody else is pulled off their work
	var chief = sim.unit_by_name("Alie")
	sim.appoint(chief, "warchief")
	for p in band: p.fled = true
	for p in lone: p.fled = true
	sim.vice_timer = 0.0
	sim._update_vice(0.05)
	var sent: Array = sim.living().filter(func(u): return u.job.get("type", "") == "attack")
	check(sent.size() == squad.size() and sent.size() > 0, "the War Chief sends exactly the hands the pack is worth (%d)" % sent.size())
	check(sent.all(func(u): return u in squad), "and exactly the ones the reckoning picked")
	sim.vice_timer = 0.0
	sim._update_vice(0.05)
	check(sim.living().filter(func(u): return u.job.get("type", "") == "attack").size() == sent.size(), "and keeps sending no more as long as it is met")
	check(sim.threat.squad(pack, pool).is_empty(), "a threat already met gets no more hands")
	var sum: Dictionary = sim.threat.summary()
	check(sum["threats"].size() == 1 and sum["threats"][0]["beasts"] == 4 and sum["threats"][0]["engaged"] == sent.size(), "the reckoning reads as data for a game master (%s)" % str(sum["threats"]))
	# a pack that strikes one person after another does not pull a squad to each
	var sim2 = _new_sim()
	for p in sim2.predators: p.fled = true
	var v1 = sim2.unit_by_name("Tuo")
	var v2 = sim2.unit_by_name("Yan")
	var i := 0
	for u in sim2.living():
		if u.role == "": sim2.set_job(u, {})
		u.pos = D.VILLAGE + Vector2(60 + i % 5 * 14, 40 + i / 5 * 14)
		i += 1
	var w1 = sim2.spawn_predator(v1.pos + Vector2(18, 0), v1.pos)
	var w2 = sim2.spawn_predator(v2.pos + Vector2(20, 4), v2.pos)
	for w in [w1, w2]:
		w.kind = "wolf"; w.hp = 28.0; w.max_hp = 28.0; w.atk = 3.5; w.def = 1.0
	sim2.react.trigger("attacked", {"victim": v1, "attacker": w1, "at": v1.pos})
	var n1: int = sim2.living().filter(func(u): return u.job.get("type", "") == "attack").size()
	sim2.react.trigger("attacked", {"victim": v2, "attacker": w2, "at": v2.pos})
	var n2: int = sim2.living().filter(func(u): return u.job.get("type", "") == "attack").size()
	check(n1 >= 1 and n2 == n1, "a pack that strikes a second person pulls no more hands than the first (%d, then %d)" % [n1, n2])
	check(n1 <= int(sim2.react.responses("attacked")[0]["count"]), "and never more than the response allows (%d)" % n1)

func test_gather_spots() -> void:
	print("\n== A crowd at one shoal stands along the bank, not on one spot ==")
	var sim = _new_sim()
	for p in sim.predators: p.fled = true
	var fish = null
	for n in sim.nodes:
		if n.kind == "fish": fish = n; break
	check(fish != null and D.is_water(fish.pos), "a shoal lies in the water")
	var spread := float(sim.RULES["gathering"]["spread"])
	var crew: Array = sim.living().filter(func(u): return u.role == "" and u.job.is_empty()).slice(0, 4)
	# Each one of a crowd has a place of their own, on land, a `spread` apart (the shoal is fished from the bank).
	var spots: Array = []
	for i in crew.size(): spots.append(sim.gather_spot(crew[i], fish, 34.0, i))
	var on_land := true
	var apart := true
	for i in spots.size():
		if D.is_water(spots[i]): on_land = false
		for j in range(i + 1, spots.size()):
			if spots[i].distance_to(spots[j]) < spread * 0.9: apart = false
	check(on_land, "every place at a shoal is on the bank")
	check(apart, "and no two of them are the same spot")
	# Sent to the shoal, they take those places instead of standing on one stone.
	fish.amount = 200.0
	for u in crew: sim.assign_gather(u, "food", {"node_id": fish.id})
	for i in 700: sim.tick(0.05) # (35 s: the walk there)
	var standing: Array = crew.filter(func(u): return u.doing == "pick")
	check(standing.size() == crew.size(), "the whole crowd is fishing (%d of %d)" % [standing.size(), crew.size()])
	var still_apart := true
	var all_on_land := true
	for i in standing.size():
		if D.is_water(standing[i].pos): all_on_land = false
		for j in range(i + 1, standing.size()):
			if standing[i].pos.distance_to(standing[j].pos) < spread * 0.8: still_apart = false
	check(all_on_land, "nobody stands in the river")
	check(still_apart, "and the fishers stand apart (%s)" % str(standing.map(func(u): return u.pos.round())))
	# The places belong to them alone: each is told which one it is (a game master sends people to a node too).
	var slots: Array = crew.map(func(u): return int(u.job.get("slot", -1)))
	check(uniq(slots).size() == slots.size(), "each has a place no one else holds (%s)" % str(slots))

func uniq(a: Array) -> Array:
	var out: Array = []
	for x in a:
		if not out.has(x): out.append(x)
	return out

func test_households_choice() -> void:
	print("\n== Households, stage 1: each person's own choice (society.md §15.3) ==")
	var sim = _new_sim()
	var u = sim.living().filter(func(o): return o.role == "")[0]
	u.traits = ["gluttonous"]
	u.calling = {}
	u.bonds = {}
	u.fatigue = 0.0
	var w := {"food": 1.0, "wood": 1.0, "rites": 0.2}
	check(sim.soc.choose_for(u, w, {}, false) == "food", "a near tie goes the way their nature leans (gluttonous: food)")
	var got := {}
	for i in 400:
		var c: String = sim.soc.choose_for(u, w)
		got[c] = int(got.get(c, 0)) + 1
	check(int(got.get("food", 0)) > int(got.get("wood", 0)) and int(got.get("wood", 0)) > 0, "drawn softly: mostly their best, sometimes the other (%s)" % str(got))
	check(int(got.get("rites", 0)) < 5, "and seldom work worth far less (%s)" % str(got))
	var big := {"food": 1000.0, "wood": 1000.0, "rites": 200.0}
	var got2 := {}
	for i in 400:
		var c: String = sim.soc.choose_for(u, big)
		got2[c] = int(got2.get(c, 0)) + 1
	check(absi(int(got2.get("wood", 0)) - int(got.get("wood", 0))) < 60, "a city's prices are drawn like a band's: each worth against their best (%s against %s)" % [str(got2), str(got)])
	u.fatigue = 100.0
	u.traits = []
	check(sim.soc.choose_for(u, {"food": 1.0, "wood": 1.02}, {}, false) == "food", "the weary turn from heavy work at a near tie")
	check(sim.soc.choose_for(u, {"food": 1.0, "wood": 3.0}, {}, false) == "wood", "but not from work worth far more")
	check(sim.soc.choose_for(u, w, {"food": true, "wood": true}) == "rites", "what can't be done is skipped: the next best")
	check(sim.soc.choose_for(u, {"food": 0.0}) == "", "nothing worth a hand: rest")
	# stage 2: risk is a cost (society.md §15.3 cost_u), measured from the harm done at a work
	u.fatigue = 0.0
	sim.soc.risk.clear()
	u.job = {"type": "gather", "res": "wood"}
	var hp0: float = u.hp
	sim.hurt_unit(u, u.max_hp * 0.3, null)
	u.hp = hp0
	sim.soc._risk_s["wood"] = 600.0
	sim.soc._measure_risk()
	check(float(sim.soc.risk.get("wood", 0.0)) > 0.0 and not sim.soc.risk.has("food"), "harm at a work is measured as its risk (%s)" % str(sim.soc.risk))
	sim.soc.risk = {"food:deer": 0.2}
	sim.soc.new_food_kind = "bush"
	check(sim.soc.risk_cost(u, "food") == 0.0, "food's risk is by kind: the berry bush doesn't carry the hunt's")
	sim.soc.new_food_kind = "deer"
	check(sim.soc.risk_cost(u, "food") > 0.0, "the hunt does")
	sim.soc.risk = {"wood": 0.05}
	check(sim.soc.choose_for(u, {"food": 1.0, "wood": 1.3}, {}, false) == "food", "a risky work is worth less: its risk costs its worth (%.2f)" % sim.soc.risk_cost(u, "wood"))
	check(sim.soc.choose_for(u, {"wood": 0.4}, {}, false) == "", "and not taken at all when the risk costs more than it is worth: rest")
	u.traits = []
	var plain: float = sim.soc.risk_cost(u, "wood")
	u.traits = ["belligerent"]
	check(sim.soc.risk_cost(u, "wood") < plain, "the belligerent fear it less")
	u.traits = ["cautious"]
	check(sim.soc.risk_cost(u, "wood") > plain, "the cautious more")
	sim.soc.risk.clear()

## Households stage 2 (society.md §15.2-§15.3): what a household keeps, its care for the
## commons, its purse, and the Steward's share fading with size.
func test_households_purses() -> void:
	print("\n== Households, stage 2: purses and civic ==")
	var sim = _new_sim()
	var u = sim.living().filter(func(o): return o.role == "")[0]
	u.traits = []
	check(sim.soc.level() == "band" and sim.soc.keep_now() == 0.0, "a band shares all: it keeps nothing")
	check(sim.soc.civic_now() > 0.95 and sim.soc.earn_factor(u) > 0.95, "and cares for the commons: the first cut's limit (%.2f)" % sim.soc.earn_factor(u))
	check(sim.living().all(func(o): return sim.soc.steward_places(o)), "so the Steward places everyone")
	var S: Dictionary = sim.soc.S.duplicate(true)
	S["households"]["civic"]["n0"] = 4.0 # (a tribe this size is past face to face)
	S["households"]["keep"]["band"] = 0.4
	S["households"]["civic"]["order"] = 0.0 # (order's coverage lifts it: here the size alone)
	sim.soc.S = S
	var c1: float = sim.soc.civic_now()
	check(c1 < 0.5, "past a face-to-face size, care for the commons falls (%.2f)" % c1)
	var placed: int = sim.living().filter(func(o): return sim.soc.steward_places(o)).size()
	check(placed > 0 and placed < sim.living().size(), "and the Steward places only a share of the idle; the rest choose for themselves (%d of %d)" % [placed, sim.living().size()])
	u.traits = ["devout"]
	var dev: float = sim.soc.civic_of(u)
	u.traits = ["lazy"]
	check(dev > sim.soc.civic_of(u), "the devout care more than the lazy")
	u.traits = []
	var f: float = sim.soc.earn_factor(u)
	check(absf(f - (0.4 + 0.6 * c1)) < 1e-6, "a work's worth to them: what they keep, and their care for what goes to all (%.2f)" % f)
	check(sim.soc.choose_for(u, {"food": 1.0, "wood": 1.0}, {}, false) == sim.soc.choose_for(u, {"food": 1.0, "wood": 1.0}, {}, false), "same prices, same pick")
	S["households"]["leisure"] = 0.5
	check(sim.soc.choose_for(u, {"food": 1.0}, {}, false) == ("" if f <= 0.5 else "food"), "work worth no more than an idle hour is not taken (factor %.2f)" % f)
	S["households"]["leisure"] = 0.0
	# purses: the worth of their work, kept and given
	for o in sim.living():
		sim.fam.of(o).purse = 0.0
		if o != u: o.job = {}
	sim.soc.public_purse = 0.0
	u.job = {"type": "gather", "res": "wood"}
	sim.soc._pay(60.0)
	var earned: float = sim.soc.work_value(u, "wood") * 60.0 / float(sim.soc.S["work"]["job_secs"])
	check(earned > 0.0 and absf(sim.soc.work_value(u, "wood") - sim.soc.rate_of("wood") * sim.soc.price_of("wood") * sim.soc.productivity(u, "wood")) < 1e-6, "a woodcutter's day is worth the wood it brings in, at the trade price (%.1f)" % earned)
	check(absf(sim.fam.of(u).purse - earned * 0.4) < 1e-4 and absf(sim.soc.public_purse - earned * 0.6) < 1e-4, "a day's work: they keep their share, the rest is tribute (%.2f, %.2f)" % [sim.fam.of(u).purse, sim.soc.public_purse])
	check(sim.soc.gini() > 0.5, "one purse among empty ones is unequal (%.2f)" % sim.soc.gini())
	var hs: Dictionary = sim.soc.summary()["households"]
	check(hs.has("keep") and hs.has("civic") and hs.has("public_purse") and hs.has("gini"), "a game master reads the households")
	var data: Dictionary = SaveGame.encode(sim)
	var sim2 = _new_sim()
	SaveGame.decode_into(sim2, data)
	check(absf(sim2.fam.of(sim2.unit_by_id(u.id)).purse - sim.fam.of(u).purse) < 1e-6 and absf(sim2.soc.public_purse - sim.soc.public_purse) < 1e-6, "purses are saved")
	check(sim.policy.C["policies"].has("tribute"), "the Council sets the tribute")
	# stage 3: what purses buy (society.md §15.4)
	var hut = sim.structures.filter(func(x): return x.type == "hut" and x.built and sim.ours(x))[0]
	var cap: int = int(D.STRUCTURES["hut"]["cap"])
	var dwellers: Array = sim.living().filter(func(o): return o.role != "child").slice(0, cap)
	for o in sim.living(): o.home_id = -1
	for o in dwellers: o.home_id = hut.id
	for o in sim.living(): sim.fam.of(o).purse = 0.0
	var rich = dwellers[0]
	sim.stock["wood"] = 500.0
	sim.stock["stone"] = 500.0
	var opts: Array = sim.upgrades_for(hut).filter(func(o): return o["why"] == "")
	check(not opts.is_empty(), "a hut can be enlarged")
	var cost_v: float = sim.soc.cost_value({"wood": opts[0]["wood"], "stone": opts[0]["stone"]})
	sim.fam.of(rich).purse = cost_v * 1.4
	sim.soc._own_t = 999.0
	check(sim.soc.household_builds(0.0) == null, "a purse short of the margin waits")
	sim.fam.of(rich).purse = cost_v * 2.0
	sim.soc._own_t = 999.0
	var did = sim.soc.household_builds(0.0)
	check(did == rich and hut.reno and hut.household == rich.id, "a household whose home is full enlarges it from its purse, and owns it")
	check(absf(sim.fam.of(rich).purse - cost_v) < 1e-4, "paying what it costs at the trade prices (%.1f left)" % sim.fam.of(rich).purse)
	check(sim.log_lines[0]["text"].contains(sim.tr(rich.name)), "the chronicle names the family")
	var own = sim.add_structure("hut", sim.dry_spot(D.VILLAGE + Vector2(-320, 200)))
	sim.complete_structure(own, null)
	own.household = homeless_id_for(sim, dwellers).id
	var sleeper = homeless_id_for(sim, dwellers)
	sleeper.pos = own.pos + Vector2(40, 0)
	sim.pick_bed(sleeper)
	check(sleeper.bed_id == own.id and sleeper.home_id == own.id, "a household sleeps in the home it owns, and that is its home by day too")
	sim.wake(sleeper)
	sleeper.home_id = -1
	own.household = -1
	# the planner's new home: its household pays its share, the public purse the rest
	var homeless = sim.living().filter(func(o): return o.role != "child" and not o in dwellers)[0]
	sim.fam.of(homeless).purse = 100.0
	sim.soc.public_purse = 100.0
	var site = sim.place_structure("hut", sim.dry_spot(D.VILLAGE + Vector2(300, -260)))
	var hv: float = sim.soc.cost_value({"wood": D.STRUCTURES["hut"]["wood"], "stone": D.STRUCTURES["hut"].get("stone", 0)})
	var buyer = sim.soc.fund_build(site, {"wood": D.STRUCTURES["hut"]["wood"], "stone": D.STRUCTURES["hut"].get("stone", 0)})
	check(buyer == homeless and site.household == homeless.id, "a new home is paid for by the household without a bed of its own (%s)" % (buyer.name if buyer else "nobody"))
	check(absf(sim.fam.of(homeless).purse - (100.0 - hv * sim.soc.keep_now())) < 1e-4 and absf(sim.soc.public_purse - (100.0 - hv * (1.0 - sim.soc.keep_now()))) < 1e-4, "its share what it keeps; the public purse the rest")
	var shrine = sim.place_structure("totem_shrine", sim.dry_spot(D.VILLAGE + Vector2(-300, -260)))
	if shrine:
		var pp: float = sim.soc.public_purse
		check(sim.soc.fund_build(shrine, {"wood": 10}) == null and sim.soc.public_purse < pp, "a public work is the public purse's")

## Walls by price (households stage 3, society.md §14.28): a wall makes the raiders' blows land
## softer on those inside, so it covers safety; the planner raises one round the homes when
## safety is short, from the public purse.
func test_walls_by_price() -> void:
	print("\n== Walls by price ==")
	var sim = _new_sim()
	sim.hz.level = "normal"
	for i in 30: sim.folk.add_family(1)
	var cid: String = sim.rivals.clans.keys()[0]
	sim.rivals.clans[cid]["relation"] = -100.0
	sim.rivals.clans[cid]["strength"] = 25.0 # (a band strong enough that our hands fall short)
	sim.soc._cache_safety_t = -100.0
	var band: Array = sim.rivals.expected_band()
	check(not band.is_empty(), "a hostile clan is expected to raid")
	check(sim.threat.need(band, 6.0) < sim.threat.need(band), "a wall's DEF makes the band's need smaller")
	var c0: float = sim.soc.safety_coverage()
	var r := {"structure": "palisade"}
	var p0: float = sim.soc.build_price(r)
	check(c0 < 1.0 and p0 > 0.0, "a palisade is priced by safety while it is short (%.3f at coverage %.2f)" % [p0, c0])
	sim.stock["wood"] = 2000.0
	var size: float = sim.improve.wall_len()
	check(size > 400.0, "a wall goes round the village's buildings (%d long)" % size)
	sim.soc.public_purse = 0.0
	check(not sim.improve.wanted().any(func(w): return w.get("structure", "") == "palisade"), "a public work waits for the public purse")
	sim.soc.public_purse = 1e6
	sim.soc._cache_safety_t = -100.0
	if true:
		check(sim.improve.wanted().any(func(w): return w.get("structure", "") == "palisade"), "with a purse to pay it, the planner wants the wall")
		var n0: int = sim.structures.size()
		var wood_before: float = sim.stock["wood"]
		sim.improve._build({"structure": "palisade", "reason": "test"}, "", "")
		check(sim.stock["wood"] < wood_before, "the Steward pays for a new wall")
		for piece in sim.structures.slice(n0): sim.demolish(piece.id)
		check(sim.stock["wood"] == wood_before, "cancelling all untouched pieces returns exactly the Steward's payment")
		sim.improve._build({"structure": "palisade", "reason": "test"}, "", "")
		var made: Array = sim.structures.slice(n0)
		var inner: Array = sim.buildings_of(D.VILLAGE).filter(func(b): return b.a == b.b and not D.STRUCTURES[b.type].has("worked") and b.type != "roadworks")
		check(made.size() > 3 and made.all(func(w): return w.type == "palisade" and w.a != w.b) and made.filter(func(w): return w.gate).size() >= int(sim.walls.C["around"]["gates_min"]), "laid round the village as pieces, with gates (%d pieces)" % made.size())
		for w in made: sim.complete_structure(w, null)
		check(inner.all(func(b): return sim.inside_wall(b.pos)), "enclosing all its buildings (%d of %d inside)" % [inner.filter(func(b): return sim.inside_wall(b.pos)).size(), inner.size()])
		sim.soc._cache_safety_t = -100.0
		check(sim.soc.safety_coverage() > c0, "and once it stands, safety is better covered (%.2f -> %.2f)" % [c0, sim.soc.safety_coverage()])
		check(sim.soc.build_price(r) == 0.0, "a second wall adds nothing")

## Households' ventures (stage 3, society.md §14.29): a workshop and a tavern raised by a
## household because they pay it.
func test_new_buildings() -> void:
	print("\n== New buildings: workshops, civic works, the food chain, the martial (0 A.D.'s models) ==")
	var sim = _new_sim()
	var at := func(dx: float, dy: float) -> Vector2: return sim.dry_spot(D.VILLAGE + Vector2(dx, dy))
	for t in ["smithy", "carpenters_shop", "tannery", "healers_house", "bathhouse", "scribes_house", "mill", "bakery", "barracks", "archery_range"]:
		check(D.STRUCTURES.has(t), "%s is a building type" % t)
	for t in ["healers_house", "bathhouse", "scribes_house", "mill", "bakery", "barracks", "archery_range"]:
		check(t in D.VILLAGE_BUILDS and t in sim.soc.S["build"]["one_counts"], "%s: the planner may raise it, and one is enough" % t)
	# a building's effects hold while one of ours stands (inv folds them like an invention's), once a type
	check(is_equal_approx(sim.inv.heal_mult(), 1.0) and is_equal_approx(sim.inv.sick_mult(), 1.0), "no healer's house: the hurt heal as ever")
	var hh = sim.add_structure("healers_house", at.call(220, 160), true)
	check(is_equal_approx(sim.inv.heal_mult(), 1.4) and is_equal_approx(sim.inv.sick_mult(), 1.4), "a healer's house: the hurt and the sick mend 40% faster")
	sim.add_structure("healers_house", at.call(-220, 200), true)
	check(is_equal_approx(sim.inv.heal_mult(), 1.4), "a second adds nothing")
	var unbuilt = sim.add_structure("bathhouse", at.call(260, -160))
	check(is_equal_approx(sim.inv.mood_bonus(), 0.0), "a bathhouse still being built lends nothing")
	sim.complete_structure(unbuilt, null)
	check(is_equal_approx(sim.inv.mood_bonus(), 4.0), "built, it lifts the mood")
	sim.add_structure("mill", at.call(-260, -180), true)
	check(is_equal_approx(sim.inv.mul("yield", "farm_plot"), 1.25) and is_equal_approx(sim.inv.mul("yield", "fishing_dock"), 1.0), "a mill: the fields give a quarter more, the docks no more")
	sim.add_structure("bakery", at.call(300, 40), true)
	check(is_equal_approx(sim.inv.mul("hunger"), 0.92), "a bakery: hunger grows more slowly")
	var def0: float = sim.inv.add("def")
	var atk0: float = sim.inv.atk_bonus()
	sim.add_structure("barracks", at.call(-300, 60), true)
	sim.add_structure("archery_range", at.call(40, 320), true)
	check(is_equal_approx(sim.inv.add("def") - def0, 2.0) and is_equal_approx(sim.inv.atk_bonus() - atk0, 1.0), "barracks +2 DEF, an archery range +1 ATK")
	check(is_equal_approx(sim.inv.gather_mult("deer", "hunt"), 1.15) and is_equal_approx(sim.inv.gather_mult("berries", "berry"), 1.0), "and the hunters bring down more game")
	sim.add_structure("scribes_house", at.call(-40, -320), true)
	check(is_equal_approx(sim.inv.mul("insight", "farming"), 1.25), "a scribes' house: a quarter more insight")
	# lost, its effect goes with it
	for o in sim.structures.filter(func(x): return x.type == "healers_house"): check(sim.demolish(o.id) == "", "a healer's house pulled down")
	check(is_equal_approx(sim.inv.heal_mult(), 1.0), "and with none left the hurt heal as ever")
	# the planner prices it by the need it serves: health short, the healer's house is worth raising; one standing, nothing
	var sim2 = _new_sim()
	var hurt: Array = sim2.living().filter(func(u): return u.role == "")
	for i in 4: hurt[i].hp = hurt[i].max_hp * 0.4
	var p_hurt: float = sim2.soc.build_price({"structure": "healers_house"})
	for u in hurt: u.hp = u.max_hp
	var p_well: float = sim2.soc.build_price({"structure": "healers_house"})
	check(p_hurt > p_well and p_hurt > float(sim2.soc.S["build"]["min_price"]), "a healer's house is worth more with people hurt (%.3f) than with everyone well (%.3f)" % [p_hurt, p_well])
	sim2.add_structure("healers_house", sim2.dry_spot(D.VILLAGE + Vector2(220, 160)), true)
	for i in 4: hurt[i].hp = hurt[i].max_hp * 0.4
	check(sim2.soc.build_price({"structure": "healers_house"}) == 0.0, "with one standing, a second is worth nothing")
	check(sim2.soc.build_price({"structure": "trading_post"}) == float(sim2.soc.S["build"]["other"]), "the trading post's effects serve no need: priced as before")
	check(sim2.soc.effect_price([{"stat": "def", "add": 2}]) >= 0.0 and sim2.soc.effect_price([{"stat": "trade_rate", "mul": 1.25}]) < 0.0, "effects that serve a need are priced, others are not")
	# the workshops are ventures: makers of their good work there, and a household owns them
	for t in ["smithy", "carpenters_shop", "tannery"]:
		check(sim.soc.is_private(t) and t in sim.soc.S["households"]["private"]["ventures"]["types"], "%s: a household's venture" % t)
	var sim3 = _new_sim()
	sim3.techs["tools"] = true
	sim3.evo.era = 2
	var maker = sim3.living().filter(func(u): return u.role == "")[0]
	var shop = sim3.add_structure("carpenters_shop", sim3.dry_spot(maker.home + Vector2(90, 40)), true)
	sim3.stock["stone"] = 5.0 # (a workshop takes a maker only with its material in store)
	check(sim3.soc.workshop_for(maker, "tools") == shop and sim3.soc.workshop_for(maker, "pots") == null, "a carpenter's shop takes toolmakers, not potters")
	check(sim3.check_invariants().is_empty(), "invariants hold")

func test_ventures() -> void:
	print("\n== Ventures: workshops and the tavern ==")
	var sim = _new_sim()
	sim.techs["pottery"] = true
	var S: Dictionary = sim.soc.S.duplicate(true)
	S["households"]["keep"]["band"] = 0.5 # (households keep a share)
	sim.soc.S = S
	sim.stock["wood"] = 500.0
	sim.stock["stone"] = 500.0
	sim.stock["food"] = 5000.0
	var grown: Array = sim.living().filter(func(u): return u.role == "")
	for i in 4: grown[i].job = {"type": "craft", "good": "pots", "struct_id": -1, "t": 0.0}
	check(sim.soc.venture_room("potters_yard") == 1 and sim.soc.venture_income("potters_yard") > 0.0, "four potters at work make room for a potters' yard that would pay (%.1f a day)" % sim.soc.venture_income("potters_yard"))
	var rich = grown[5]
	var v: float = sim.soc.cost_value(sim.place_cost("potters_yard"))
	sim.fam.of(rich).purse = v * 2.0
	sim.soc._venture_t = 999.0
	var who = sim.soc._ventures(0.0)
	var yard = sim.structures.filter(func(x): return x.type == "potters_yard").back() if sim.structures.any(func(x): return x.type == "potters_yard") else null
	check(who == rich and yard != null and yard.household == rich.id, "the richest household raises it, and owns it")
	check(absf(sim.fam.of(rich).purse - v) < 1e-4, "paying its cost from its purse")
	sim.complete_structure(yard, null)
	var potter = grown[0]
	potter.job = {}
	sim.fam.of(potter).purse = 50.0
	check(sim.soc.assign_craft(potter, "pots") and int(potter.job["struct_id"]) == yard.id, "a potter now works at the yard")
	potter.inside = yard.id
	var p0: float = sim.fam.of(rich).purse
	for i in 400: sim.soc.do_craft(potter, potter.job, 0.1)
	check(sim.fam.of(rich).purse > p0 and sim.fam.of(potter).purse < 50.0, "and pays the yard's family its fee for each pot (%.1f)" % (sim.fam.of(rich).purse - p0))
	# the tavern: brewing while food is plentiful
	var tav = sim.add_structure("tavern", sim.dry_spot(D.VILLAGE + Vector2(260, 200)))
	sim.complete_structure(tav, null)
	tav.household = grown[6].id
	sim.fam.of(grown[6]).purse = 0.0
	sim.FOOD_STORE_BASE = 100000 # (room to keep the plenty)
	var g0: float = float(sim.stock.get("goods", 0.0))
	var f0: float = sim.stock["food"]
	sim.soc._cache_secure_t = -100.0
	check(sim.soc.food_security() >= float(D.STRUCTURES["tavern"]["brew"]["secure"]), "with the stores full, food is secure (%.2f)" % sim.soc.food_security())
	sim.soc._brew(D.DAY_LEN)
	check(float(sim.stock["goods"]) > g0 and sim.stock["food"] < f0 and sim.fam.of(grown[6]).purse > 0.0, "a tavern brews surplus food into comforts, and its family profits (%.1f)" % sim.fam.of(grown[6]).purse)
	sim.stock["food"] = 0.0
	sim.soc._cache_secure_t = -100.0
	var g1: float = float(sim.stock["goods"])
	sim.soc._brew(D.DAY_LEN)
	check(float(sim.stock["goods"]) == g1, "no brewing while food is short")

## Prices that move with trade (households stage 4, society.md §14.30).
func test_market() -> void:
	print("\n== Prices that move with trade ==")
	var sim = _new_sim()
	var base: float = sim.soc.base_price("pots")
	check(sim.soc.price_of("pots") == base, "a good starts at its base price")
	for g in sim.soc.S["market"]["goods"]: sim.stock[g] = 1000.0 # (all plentiful but pots)
	sim.stock["pots"] = 0.0
	sim.soc._trade_prices(D.DAY_LEN)
	var scarce: float = sim.soc.price_of("pots")
	check(scarce > base and sim.soc.price_of("wood") < sim.soc.base_price("wood"), "none in store and some wanted: the price rises against the plentiful (%.2f -> %.2f)" % [base, scarce])
	var idx := 0.0
	for g in sim.soc.market: idx += sim.soc.market[g] / sim.soc.base_price(g)
	check(absf(idx / sim.soc.market.size() - 1.0) < 0.05, "the price level stays at 1: only relative prices move (%.3f)" % (idx / sim.soc.market.size()))
	var u = sim.living().filter(func(o): return o.role == "")[0]
	check(sim.soc.work_value(u, "pots") > 0.0, "a potter's day is worth more at the new price")
	for i in 60: sim.soc._trade_prices(D.DAY_LEN)
	check(sim.soc.price_of("pots") <= base * float(sim.soc.S["market"]["clamp"][1]) + 1e-6 and sim.soc.price_of("pots") > scarce, "scarcity keeps raising it, up to its ceiling (%.2f)" % sim.soc.price_of("pots"))
	sim.stock["pots"] = 5000.0
	for i in 60: sim.soc._trade_prices(D.DAY_LEN)
	check(sim.soc.price_of("pots") < base, "a glut brings it below its base (%.2f)" % sim.soc.price_of("pots"))
	check(sim.soc.price_of("lore") == sim.soc.base_price("lore"), "what isn't traded keeps its base price")
	sim.soc.market = {"wood": 1.0}
	check(sim.soc.summary()["prices"].has("wood"), "a game master reads the prices")

## Goods owned by households (stage 4, society.md §14.31): handed out from the store to
## those with least, paid for by the share a household keeps; their effects are each owner's.
func test_home_ownership() -> void:
	print("\n== Homes are a family's: held by who lives there, passed to kin ==")
	var sim = _new_sim()
	var hut = sim.structures.filter(func(s): return s.type == "hut" and s.built and sim.ours(s))[0]
	hut.household = -1
	var grown: Array = sim.living().filter(func(u): return u.role != "child")
	var a = grown[0]
	var b = grown[1]
	var c = grown[2]
	for u in sim.living(): if u.home_id == hut.id: u.home_id = -1
	a.home_id = hut.id
	c.home_id = hut.id
	b.parent_id = a.id # (b's line came from a's)
	b.home_id = -1 # (and has no home of their own)
	sim.soc.keep_homes(100.0)
	check(hut.household == a.id, "a home nobody owns is held by the family that lives in it (%d, %d)" % [hut.household, a.id])
	check(sim.soc.owner_head(hut) == a and sim.soc.owner_of(hut) == sim.fam.of(a) and sim.soc.home_owned(a) == hut, "owner_of and home_owned agree")
	sim.soc.keep_homes(100.0)
	check(hut.household == a.id, "and it stays theirs")
	sim.kill_unit(a, null)
	check(sim.soc.owner_of(hut) == null, "a dead owner owns nothing")
	sim.soc.keep_homes(100.0)
	check(hut.household == b.id, "it passes to their kin, though they live elsewhere (%d)" % hut.household)
	sim.kill_unit(b, null)
	sim.soc.keep_homes(100.0)
	check(hut.household == c.id, "with no kin left, to another family that lives there (%d)" % hut.household)
	c.home_id = -1
	sim.kill_unit(c, null)
	sim.soc.keep_homes(100.0)
	check(hut.household == -1, "with nobody, it is the tribe's again (%d)" % hut.household)
	check(sim.log_lines.any(func(l): return "passes to" in str(l["text"])), "the chronicle tells it")

## Families, step 1 (docs/families.md §6): everyone founds a family of one, which owns the
## purse, the goods and the homes; kin read families; old saves are converted.
func test_families() -> void:
	print("\n== Families of one ==")
	var sim = _new_sim()
	var people: Array = sim.living()
	check(people.all(func(u): return u.family_id == u.id and sim.fam.of(u).members == [u.id] and sim.fam.of(u).head_id == u.id), "every founder heads a family of one, with their own id")
	check(sim.fam.list.size() == sim.units.size(), "one family a person (%d, %d)" % [sim.fam.list.size(), sim.units.size()])
	var orphan = sim.folk.make_child("Tam", null)
	sim.units.append(orphan)
	sim.tick(0.05)
	check(orphan.family_id == orphan.id and sim.fam.of(orphan).founded_t > 0.0, "a child with no parent founds a family at the next tick")
	# step 2: born into the parent's family
	var kid = sim.folk.make_child("Kesh", people[0])
	sim.units.append(kid)
	sim.tick(0.05)
	var f0 = sim.fam.of(people[0])
	check(kid.family_id == f0.id and f0.members == [people[0].id, kid.id] and sim.fam.list.size() == sim.units.size() - 1, "a newborn is born into the parent's family")
	check(sim.life.kin(kid, people[0]) and sim.fam.households().count(f0) == 1, "kin, and still one household")
	people[0].calling = {"potter": 40.0}
	kid.born_t = -1e6
	sim.folk.come_of_age(kid)
	check(absf(float(kid.calling.get("potter", 0.0)) - 40.0 * float(sim.fam.C["calling_share"])) < 1e-6, "coming of age, a share of the parent's calling (%s)" % str(kid.calling))
	# the parent is drawn first from families with room at home
	var housed = people[5]
	var hut = sim.structures.filter(func(x): return x.type == "hut" and sim.ours(x) and x.built)[0]
	for o in sim.living():
		if o.home_id == hut.id: o.home_id = -1
	hut.household = sim.fam.of(housed).id
	housed.home_id = hut.id
	var cands: Array = [people[6], housed, people[7]]
	var hits := 0
	for i in 600:
		if sim.fam.pick_parent(cands) == housed: hits += 1
	var want := float(sim.fam.C["births"]["room"]) / (float(sim.fam.C["births"]["room"]) + 2.0)
	check(absf(hits / 600.0 - want) < 0.07, "a parent whose family has room at home is drawn more often (%.2f, ~%.2f)" % [hits / 600.0, want])
	var newcomers: Array = sim.folk.add_family(1, "")
	check(sim.fam.of(newcomers[0]).origin == "newcomer", "a newcomer's family says so")
	# the money is the family's
	var u = people[1]
	sim.fam.of(u).purse = 12.5
	check(sim.soc.purse_of(u) == 12.5 and sim.soc.summary()["households"]["purses"] >= 12.5, "the purse is the family's, and the summary counts it")
	# a family of two (an adoption by hand: step 2's births do this): kin, a shared purse, the goods per member
	var a = people[2]
	var b = people[3]
	var fa = sim.fam.of(a)
	sim.fam.of(b).members.erase(b.id)
	fa.members.append(b.id)
	b.family_id = fa.id
	check(sim.life.kin(a, b) and b in sim.life.kin_of(a) and a in sim.life.kin_of(b), "members of one family are kin")
	check(sim.soc.purse_of(b) == fa.purse, "and share a purse")
	fa.goods = {"tools": 1.0}
	check(absf(sim.soc.own_coverage(a, "tools") - 0.5) < 1e-6, "one tool between two grown-ups covers each by half")
	var hs: Array = sim.fam.households()
	check(hs.count(fa) == 1, "a family is one household in the spread, however many earn for it")
	# a family ends with its last member; its home passes on
	var c = people[4]
	var fc = sim.fam.of(c)
	sim.kill_unit(c, null)
	sim.fam.settle_ended()
	check(fc.ended_t >= 0.0 and fc.end_cause == "died out" and not sim.fam.alive(fc), "a family ends when its last member dies (%s)" % fc.end_cause)
	sim.kill_unit(a, null)
	sim.fam.settle_ended()
	check(sim.fam.alive(fa) and sim.fam.head(fa) == b and fa.head_id == b.id, "a family with a member left goes on, and the next speaks for it")
	# the next head: the ablest grown member, not a child
	var g1 = sim.folk.make_child("Ash", b)
	var g2 = sim.folk.make_child("Bry", b)
	sim.units.append(g1)
	sim.units.append(g2)
	g1.role = ""
	g2.role = ""
	g2.title = "Steward"
	var kid2 = sim.folk.make_child("Cub", b)
	sim.units.append(kid2)
	for k in g1.skills: g1.skills[k]["lv"] = 0
	for k in g2.skills: g2.skills[k]["lv"] = 0
	sim.kill_unit(b, null)
	sim.fam.settle_ended()
	check(fa.head_id == g2.id, "a new head: the one with an office (%d, %d)" % [fa.head_id, g2.id])
	# an ended family's purse passes to its members' kin, and the chronicle tells it
	var lone = sim.folk.make_child("Dov", g1)
	sim.units.append(lone)
	var fl = sim.fam.found(lone) # (a branch of its own, by hand: step 3's splits)
	check(not lone in sim.fam.living_members(fa), "one who founds a family of their own is no longer of the old one")
	var lone2 = sim.folk.make_child("Eli", lone) # (born into it: a house of two)
	sim.units.append(lone2)
	fl.purse = 30.0
	var fa_p: float = fa.purse
	sim.kill_unit(lone2, null)
	sim.kill_unit(lone, null)
	sim.fam.settle_ended()
	check(not sim.fam.alive(fl) and absf(fa.purse - fa_p - 30.0) < 1e-6 and fl.purse == 0.0, "an ended family's purse passes to its kin's family (%.1f)" % (fa.purse - fa_p))
	check(sim.log_lines.any(func(l): return "has died out" in str(l["text"])), "the chronicle tells the end of a house")
	check(sim.soc.summary()["households"].has("gini_per_head"), "the spread is read per family and per head")
	# step 3: a crowded family loses a member to a branch; the bond with the head decides who
	var sp = _new_sim()
	var top = sp.living().filter(func(x): return x.role == "")[0]
	var ft = sp.fam.of(top)
	var kin3: Array = []
	for i in 4:
		var k = sp.folk.make_child("Kin%d" % i, top)
		sp.units.append(k)
		k.role = ""
		kin3.append(k)
	var kid3 = sp.folk.make_child("Pup", kin3[2])
	sp.units.append(kid3)
	sp.life.set_bond(kin3[0], top, 80.0)
	sp.life.set_bond(kin3[2], top, -80.0)
	ft.purse = 100.0
	ft.brought[kin3[2].id] = 30.0
	sp.fam.C = sp.fam.C.duplicate(true)
	sp.fam.C["split"]["chance"] = 1.0
	sp.fam.C["ask"]["split_min"] = 99 # (the plain rule: no question put to the chieftain)
	check(sp.fam.living_members(ft).size() == 6 and sp.fam.beds_of(ft) == int(sp.fam.C["split"]["homeless_beds"]), "a homeless family of six is crowded")
	var br: Array = sp.fam.splits()
	check(br.size() == 1 and sp.fam.of(kin3[2]) == br[0] and br[0].parent_family == ft.id and br[0].origin == "born", "the one on worst terms with the head founds a branch")
	check(sp.fam.of(kid3) == br[0] and sp.fam.living_members(ft).size() == 4, "taking their young child with them")
	check(absf(br[0].purse - 30.0) < 1e-6 and absf(ft.purse - 70.0) < 1e-6, "and what they brought into the purse")
	check(sp.log_lines.any(func(l): return "hearth of their own" in str(l["text"])), "the chronicle tells it")
	sp.fam.C["split"]["chance"] = 0.0
	check(sp.fam.splits().is_empty(), "with no chance, nobody splits")
	# despair: one member alone founds a branch; a family whose head despairs leaves together
	sp.life.on = true
	var lone3 = kin3[1]
	lone3.morale = 0.0
	lone3.low_t = 1e6
	sp.life._morale(lone3, 1.0)
	check(sp.fam.of(lone3) != ft and sp.fam.of(lone3).members == [lone3.id] and sp.life.pending == "", "one alone in despair keeps a hearth of their own, nobody asked")
	top.morale = 0.0
	top.low_t = 1e6
	sp.life._morale(top, 1.0)
	check(sp.life.pending == "discontent" and sp.life.pending_who == top.id, "a family whose head despairs asks to leave")
	sp.life.depart(top, true)
	check(sp.fam.living_members(ft).all(func(x): return x.role == "leaving") and sp.fam.living_members(ft).size() == 3, "and leaves together (%d)" % sp.fam.living_members(ft).size())
	var sm: Dictionary = sim.fam.summary()
	check(int(sm["ended"]) >= 2 and int(sm["living"]) == sim.fam.list.size() - int(sm["ended"]) and not (sm["largest"] as Array).is_empty() and (sm["largest"] as Array).size() <= 5, "a game master reads the families (%d living, %d ended)" % [sm["living"], sm["ended"]])
	# saved, and an old save converted
	var data: Dictionary = SaveGame.encode(sim)
	var sim2 = _new_sim()
	SaveGame.decode_into(sim2, data)
	check(sim2.fam.of(sim2.unit_by_id(b.id)).id == fa.id and sim2.fam.of(sim2.unit_by_id(b.id)).goods.get("tools", 0.0) == 1.0, "families are saved")
	var old: Dictionary = SaveGame.encode(sim)
	old.erase("fam")
	for e in old["units"]:
		e.erase("family_id")
		var f = sim.fam.of(sim.unit_by_id(int(e["id"])))
		e["purse"] = f.purse if f.members[0] == int(e["id"]) else 0.0
		e["goods"] = {"cloth": 1.0} if int(e["id"]) == u.id else {}
	var sim3 = _new_sim()
	SaveGame.decode_into(sim3, old)
	var u3 = sim3.unit_by_id(u.id)
	check(sim3.fam.list.size() == sim3.units.size() and sim3.units.all(func(x): return x.family_id == x.id), "an old save: each person founds a family of one")
	check(sim3.soc.purse_of(u3) == 12.5 and float(sim3.fam.of(u3).goods.get("cloth", 0.0)) == 1.0, "taking their purse and goods with them")

## Families step 4 (docs/families.md §6): colours, the chieftain's questions, the game master's verbs.
func test_marriage() -> void:
	var sp = _new_sim()
	sp.fam.C = sp.fam.C.duplicate(true)
	var mc: Dictionary = sp.fam.C["marriage"]
	var grown: Array = sp.living().filter(func(x): return x.role == "")
	var a = grown[0]
	var b = grown[1]
	var c = grown[2]
	var fa = sp.fam.of(a)
	var fb = sp.fam.of(b)
	check(fa != fb, "the founders are of different houses")
	# a match: a bond high for marriage.days, then a chance a day
	mc["chance"] = 1.0
	sp.life.set_bond(a, b, 90.0)
	for o in grown:
		for p in grown:
			if p != o and not (o in [a, b] and p in [a, b]): sp.life.set_bond(o, p, minf(sp.life.bond(o, p), 10.0))
	sp.fam.marriages()
	check(sp.fam.spouse_of(a) == null, "not on the first day the bond stands high")
	sp.time += preload("res://scripts/data.gd").DAY_LEN * (int(mc["days"]) + 1)
	var wed: Array = sp.fam.marriages()
	check(wed.size() == 1 and sp.fam.spouse_of(a) == b and sp.fam.spouse_of(b) == a, "after marriage.days they wed")
	check(sp.life.kin(a, b) and b in sp.life.kin_of(a), "spouses are kin to each other")
	check(is_equal_approx(sp.fam.tie(fa, fb), float(mc["ally"])) and sp.fam.allied(a, b), "the families are allied")
	check(sp.fam.of(a) == fa and sp.fam.of(b) == fb, "nobody moves: each stays in their own house")
	check(sp.fam.why_not_wed(a, c) == "married" and not sp.fam.marry(a, c), "one married can't marry again")
	check(sp.check_invariants().is_empty(), "the invariants hold (%s)" % str(sp.check_invariants()))
	# allies come to each other's defence
	var ps: Array = sp.predators.slice(0, 1)
	if not ps.is_empty():
		var x = grown[3]
		sp.fam.set_tie(sp.fam.of(x), fa, 0.0)
		var s0: float = sp.threat.score(x, ps, a)
		sp.fam.set_tie(sp.fam.of(x), fa, 50.0)
		check(sp.threat.score(x, ps, a) > s0, "an ally comes to the defence sooner")
		sp.fam.set_tie(sp.fam.of(x), fa, 0.0)
	# the alliance drifts toward what the marriages hold up
	sp.fam.set_tie(fa, fb, 80.0)
	sp.fam.drift_ties()
	check(sp.fam.tie(fa, fb) < 80.0 and sp.fam.tie(fa, fb) >= float(sp.fam.C["alliance"]["hold"]), "a strong alliance drifts down to what a marriage holds")
	# a quarrel wears it
	var t0: float = sp.fam.tie(fa, fb)
	sp.fam.on_quarrel(a, b)
	check(sp.fam.tie(fa, fb) < t0, "a quarrel wears the alliance")
	# widowed: no longer married, may marry again; the alliance fades
	sp.kill_unit(b, null)
	check(sp.fam.spouse_of(a) == null and sp.fam.why_not_wed(a, c) == "", "a widow may marry again")
	sp.fam.set_tie(fa, fb, 30.0)
	sp.fam.drift_ties()
	check(sp.fam.tie(fa, fb) < 30.0, "with the spouse dead the alliance fades")
	# the heir of last resort: an allied house
	var d = grown[4]
	var fd = sp.fam.of(d)
	sp.fam.set_tie(fd, fa, 50.0)
	check(sp.fam.heir_of(fd) == fa, "an allied house is the heir of last resort")
	# kin may not wed, nor two of the same parent
	var k1 = sp.folk.make_child("Kid1", a)
	sp.units.append(k1)
	k1.role = ""
	check(sp.fam.why_not_wed(a, k1) != "", "parent and child may not wed")
	var k2 = sp.folk.make_child("Kid2", a)
	sp.units.append(k2)
	k2.role = ""
	sp.fam.split(k2, false)
	check(sp.fam.why_not_wed(k1, k2) == "kin", "two of the same parent may not wed, though of different houses")
	# across a feud: asked with the storyteller on, never with it off
	var e = grown[5]
	var fe = sp.fam.of(e)
	sp.fam.set_tie(fa, fe, -60.0)
	sp.life.set_bond(a, e, 90.0)
	sp.fam.courting.clear()
	sp.fam.marriages()
	sp.time += preload("res://scripts/data.gd").DAY_LEN * (int(mc["days"]) + 1)
	sp.fam.asked_day = -1000
	sp.set_storyteller(false)
	sp.fam.marriages()
	check(sp.fam.spouse_of(a) == null and sp.fam.pending == "", "storyteller off: no match across a feud")
	sp.set_storyteller(true)
	sp.fam.marriages()
	check(sp.fam.pending == "family_marriage" and sp.fam.spouse_of(a) == null, "storyteller on: the chieftain is asked (%s)" % sp.fam.pending)
	var view: Dictionary = sp.event_def("family_marriage")
	check((view["options"] as Array).size() == 3 and tr(e.name) in str(view["text"]), "the question names the pair")
	sp.fam.pending = ""
	sp.pending_event = "family_marriage"
	sp.resolve_event("family_marriage", 1)
	check(sp.fam.spouse_of(a) == e and sp.fam.tie(fa, fe) > -60.0 + float(mc["ally"]), "blessing it with a feast weds them and mends the feud")
	# the game master's verbs and the condition
	sp.story.run([{"divorce": true, "who": "id:%d" % a.id}], null)
	check(sp.fam.spouse_of(a) == null and sp.fam.spouse_of(e) == null, "divorce ends a marriage")
	sp.story.run([{"marry": "id:%d" % c.id, "who": "id:%d" % e.id}], null)
	check(sp.fam.spouse_of(c) == e, "marry weds two")
	sp.story.run([{"ally": 40, "who": "id:%d" % c.id, "with": "id:%d" % d.id}], null)
	check(sp.fam.tie(sp.fam.of(c), fd) >= 40.0, "ally raises an alliance")
	check(sp.story.holds({"family": {"married": 1, "allied": 1}}) and not sp.story.holds({"family": {"married": 99}}), "the family condition counts couples and alliances")
	var sm: Dictionary = sp.fam.summary()
	check(int(sm["married"]) >= 1 and not (sm["alliances"] as Array).is_empty() and sp.fam.row_of(fd).has("allies"), "the summary tells marriages and alliances")
	sp.story.run([{"marry": "all", "who": "all"}, {"ally": 1e9, "who": "all"}], null)
	check(sp.check_invariants().is_empty(), "junk changes nothing it shouldn't (%s)" % str(sp.check_invariants()))

func test_automated_mode() -> void:
	var sim = _new_sim()
	sim.stock["food"] = 200
	var asked := []
	sim.event_fired.connect(func(id): asked.append(id))
	# off: a dilemma waits for the player
	sim._fire_event("overpop")
	check(sim.paused and sim.pending_event == "overpop", "off: a dilemma pauses the game and waits")
	sim.auto.set_on(true)
	check(sim.improve.on and sim.auto.on, "on: the Steward lays out improvements")
	sim.tick(0.05)
	check(sim.pending_event == "" and not sim.paused and int(sim.auto.tally["decided"]) == 1, "turned on, it answers what was waiting and the game runs on")
	check(sim.unit_by_id(sim.vice["steward"]) != null, "it appoints a Steward when there is none")
	check(sim.log_lines.any(func(e): return "Automated" in e["text"]), "what it decided is in the chronicle")
	# a new dilemma never pauses
	sim._fire_event("chosen")
	check(not sim.paused and sim.pending_event == "chosen", "on: a dilemma doesn't pause the game")
	sim.tick(0.05)
	check(sim.pending_event == "", "it is answered at the next tick")
	# a routine dilemma takes its routine answer
	sim.steward_routine = false
	var st = sim.unit_by_id(sim.vice["steward"])
	sim._fire_event("festival")
	check(sim.auto.decide("festival") == int(sim.DILEMMAS["festival"]["routine"]["prefer"][0]), "a routine matter takes the routine answer")
	sim.tick(0.05)
	check(sim.pending_event == "", "and is answered")
	sim.steward_routine = true
	# a contract's emergency
	var u = sim.contracts.available_helpers()[0]
	var r: Dictionary = sim.contracts.seal(u, "settle", "Found a new settlement")
	var c = r["contract"]
	c.abort_reason = "enemy_attack"
	c.status = "interrupted"
	sim.tick(0.05)
	check(c.status != "interrupted" and not sim.paused and int(sim.auto.tally["emergencies"]) == 1, "an interrupted contract is answered (%s)" % c.status)
	# an envoy at a clan's fire
	var cid: String = sim.rivals.clans.keys()[0]
	var e = sim.contracts.available_helpers()[0]
	sim.rivals.clans[cid]["envoy"] = e.id
	e.role = "envoy"
	sim.rivals.envoy_arrived(e, cid)
	check(not sim.paused and e.role == "" and int(sim.auto.tally["parleys"]) == 1 and sim.rivals.clans[cid]["envoy"] == -1, "an envoy's parley is held without the player, and they come home")
	# endings: a victory goes on; a defeat waits for the HUD
	check(sim.auto.pick("overpop", "last") == (sim.event_def("overpop")["options"] as Array).size() - 1, "pick: first or last")
	sim.legacy.pending = "defeat"
	sim._fire_event("defeat")
	sim.tick(0.05)
	check(sim.pending_event == "defeat", "a defeat is left to the screen (a new chronicle)")
	sim.pending_event = ""
	# daily: rules and contracts
	var times := {}
	sim.auto.run_rules({"rules": [{"when": {}, "do": [{"mood": 1}], "once": true}]}, times)
	check(times.has(0), "the policy's rules run")
	# off again: decisions are the player's
	sim.auto.set_on(false)
	sim._fire_event("overpop")
	check(sim.paused, "off: a dilemma pauses again")
	sim.resolve_event("overpop", 0)
	check(sim.auto.summary().has("tally") and sim.check_invariants().is_empty(), "summary and invariants (%s)" % str(sim.check_invariants()))
	sim.dispose()
	# a whole automated day: nothing ever waits
	var g = _new_sim()
	g.hz.level = "normal"
	g.director.on = true
	g.auto.set_on(true)
	var waits := 0
	for i in int(preload("res://scripts/data.gd").DAY_LEN * 2 / 0.1):
		g.tick(0.1)
		if g.paused: waits += 1
	check(waits == 0 and g.check_invariants().is_empty(), "two automated days: the game never paused (%d) and holds together" % waits)
	g.dispose()

func test_skills_fade() -> void:
	var sp = _new_sim()
	var u = sp.living().filter(func(x): return x.role == "")[0]
	var day: float = preload("res://scripts/data.gd").DAY_LEN
	var fc: Dictionary = sp.SKILL_RULES["fade"]
	var grace := float(fc["grace"])
	# practised: nothing fades within the grace
	u.skills["forage"] = {"lv": 4, "xp": 10.0}
	sp.gain_xp(u, "forage", 1.0)
	sp.time += day * (grace - 1.0)
	check(sp.fade_skills(1.0) == 0 and u.lv("forage") == 4, "a skill practised lately doesn't fade")
	# unused past the grace: XP falls, then a level
	sp.time += day * 2.0
	var xp0 := float(u.skills["forage"]["xp"])
	sp.fade_skills(1.0)
	check(float(u.skills["forage"]["xp"]) < xp0, "unused past the grace, its XP falls")
	var lost := 0
	for i in 40: lost += sp.fade_skills(1.0)
	var floor_lv := int(floor(4 * float(fc["retain"])))
	check(lost > 0 and u.lv("forage") == floor_lv and int(u.skills["forage"]["peak"]) == 4, "it falls to its peak x retain and no lower (%d)" % u.lv("forage"))
	# practice again: grace again
	sp.gain_xp(u, "forage", 1.0)
	check(sp.fade_skills(5.0) == 0, "practice starts the grace again")
	# a rank is never lost: a master stays a master
	u.skills["craft"] = {"lv": 10, "xp": 0.0, "t": sp.time - day * 100.0}
	for i in 200: sp.fade_skills(1.0)
	check(sp.ranks.rank(u, "craft") == "master" and u.lv("craft") >= sp.ranks.min_lv("master"), "a master keeps their rank (lv %d)" % u.lv("craft"))
	# a high level fades slower than a low one
	var a = {"lv": 2, "xp": 30.0, "t": -1e9}
	var b = {"lv": 8, "xp": 30.0, "t": -1e9}
	var c: Dictionary = fc.duplicate()
	sp.fade_one(a, 1.0, c, 0, sp.xp_need)
	sp.fade_one(b, 1.0, c, 0, sp.xp_need)
	check(30.0 - float(a["xp"]) > 30.0 - float(b["xp"]), "a high level fades slower")
	# weapons fade too, but mastery stays
	var m := int(sp.arms.C["mastery"]["master_lv"])
	u.arms["club"] = {"lv": m, "xp": 0.0, "t": -1e9}
	u.arms["sling"] = {"lv": 5, "xp": 0.0, "t": -1e9}
	for i in 200: sp.arms.fade(u, 1.0)
	check(int(u.arms["club"]["lv"]) == m and int(u.arms["sling"]["lv"]) == int(floor(5 * float(fc["retain"]))), "a mastered weapon stays mastered, another fades to its floor")
	# children and the dead don't fade; nor anything when fading is off
	var off: Dictionary = sp.SKILL_RULES.duplicate(true)
	off["fade"]["on"] = false
	sp.SKILL_RULES = off
	u.skills["combat"] = {"lv": 6, "xp": 0.0, "t": -1e9}
	check(sp.fade_skills(10.0) == 0 and u.lv("combat") == 6, "fading off: nothing fades")
	sp.dispose()

func test_family_verbs() -> void:
	var sp = _new_sim()
	sp.fam.C = sp.fam.C.duplicate(true)
	var grown: Array = sp.living().filter(func(x): return x.role == "")
	var top = grown[0]
	var ft = sp.fam.of(top)
	check(ft.color == top.color, "a founder's family wears the founder's colour")
	var kin: Array = []
	for i in 5:
		var k = sp.folk.make_child("Kin%d" % i, top)
		sp.units.append(k)
		k.role = ""
		kin.append(k)
	check(kin.all(func(k): return k.color == ft.color), "a child wears its family's colour")
	# a big house's split is asked
	sp.fam.C["split"]["chance"] = 1.0
	sp.life.set_bond(kin[3], top, -80.0)
	check(sp.fam.splits().is_empty() and sp.fam.pending == "family_split" and sp.fam.pending_vars.get("who", "") == "id:%d" % kin[3].id, "a big house asks before a member leaves it")
	var view: Dictionary = sp.event_def("family_split")
	check((view["options"] as Array).size() == 3 and tr(kin[3].name) in str(view["text"]), "the question names who would go (%s)" % view["text"])
	sp.fam.pending = ""
	sp.pending_event = "family_split"
	sp.resolve_event("family_split", 0)
	var br = sp.fam.of(kin[3])
	check(br != ft and br.parent_family == ft.id and sp.fam.pending_vars.is_empty(), "letting them go founds the branch")
	var dh := absf(br.color.h - ft.color.h)
	check(br.color != ft.color and minf(dh, 1.0 - dh) < 0.1, "a branch wears a shade of its house's colour")
	check(kin[3].color == br.color, "and its founder wears it")
	var before: int = sp.fam.living_members(ft).size()
	check(sp.fam.splits().size() == 1 and sp.fam.pending == "" and sp.fam.living_members(ft).size() == before - 1, "within ask.every_days the rule runs without asking")
	sp.fam.C["split"]["chance"] = 0.0
	# an unclear heir is asked
	sp.fam.C["ask"]["heir_min"] = 2
	sp.fam.asked_day = -1000
	var ms: Array = sp.fam.living_members(ft)
	for m in ms:
		for k in m.skills: m.skills[k]["lv"] = 0
		m.title = ""
		m.career = ""
	ms = ms.filter(func(m): return m != top)
	sp.kill_unit(top, null)
	sp.fam.settle_ended()
	check(sp.fam.pending == "family_heir" and ft.head_id == ms[0].id and sp.fam.pending_vars.get("rival_who", "") == "id:%d" % ms[1].id, "an unclear heir is asked (%s)" % sp.fam.pending)
	sp.fam.pending = ""
	sp.pending_event = "family_heir"
	sp.resolve_event("family_heir", 1)
	check(ft.head_id == ms[1].id, "the chieftain may set the custom aside")
	# the game master's verbs
	var other = grown[1]
	var fo = sp.fam.of(other)
	sp.story.run([{"join_family": "id:%d" % other.id, "who": "id:%d" % ms[0].id}], null)
	check(sp.fam.of(ms[0]) == fo and ms[0].color == fo.color and fo.history.any(func(h): return h["what"] == "joined"), "join_family takes someone into a house")
	sp.story.run([{"family_head": true, "who": "id:%d" % ms[0].id}], null)
	check(fo.head_id == ms[0].id, "family_head names who speaks for it")
	fo.purse = 40.0
	fo.brought[ms[0].id] = 20.0
	sp.story.run([{"found_family": true, "who": "id:%d" % ms[0].id}], null)
	var nf = sp.fam.of(ms[0])
	check(nf != fo and nf.purse == 0.0 and fo.purse == 40.0 and fo.head_id == other.id, "found_family: a hearth of their own, taking nothing")
	sp.story.run([{"found_family": true, "who": "id:%d" % ms[0].id}], null)
	check(sp.fam.of(ms[0]) == nf, "one alone in their family stays as they are")
	sp.story.run([{"family_split": true, "who": "all"}], null)
	check(sp.fam.of(ms[1]) == ft, "family actions never take \"all\"")
	# the condition
	var sm: Dictionary = sp.fam.summary()
	check(sp.story.holds({"family": {"living": sm["living"], "largest": 2, "branches": 1}}), "the family condition reads the families")
	check(not sp.story.holds({"family": {"largest": 999}}) and not sp.story.holds({"family": {"bogus": 1}}) and not sp.story.holds({"family": "x"}), "an unmet, unknown or malformed family condition never holds")
	check(sp.fam.ranked(1)[0].id == (sm["largest"] as Array)[0]["id"] and sm.has("asking"), "the families ranked for the HUD")
	# a save from before colours: the founder's
	var fz = sp.fam.of(other)
	fz.color = Color(0, 0, 0, 0)
	sp.fam.loaded()
	check(fz.color == sp.unit_by_id(fz.founder_id).color, "an old save's families take their founders' colours")

func test_merge_settlements() -> void:
	print("\n== Settlements that grow together become one ==")
	var sim = _new_sim()
	var M: Dictionary = sim.RULES["merge"]
	var far := Vector2.INF # (a point on the village's land, far from it)
	for k in range(20, 2, -1):
		for a in 16:
			var p: Vector2 = D.VILLAGE + Vector2.from_angle(a * TAU / 16) * 150.0 * k
			if p.x > 100 and p.y > 100 and p.x < D.W - 100 and p.y < D.H - 100 and not D.is_water(p) and D.same_side(p, D.VILLAGE) and p.distance_to(D.VILLAGE) > float(M["within"]) + 1400:
				far = p
				break
		if far != Vector2.INF: break
	check(far != Vector2.INF, "found land far from the village")
	var outposts: Array = []
	for off in [Vector2.ZERO, Vector2(float(M["within"]) * 0.6, 0)]:
		var c := E.Contract.new()
		c.id = sim.uid(); c.kind = "settle"; c.status = "done"; c.site = far + off
		sim.contracts.list.append(c)
		outposts.append(c)
	var a: Vector2 = outposts[0].site
	var b: Vector2 = outposts[1].site
	sim.add_structure("hut", b + Vector2(30, 30), true, "contract:%d" % outposts[1].id)
	var movers: Array = sim.living().slice(0, 3)
	movers[0].home = a
	movers[1].home = b
	movers[2].home = b
	check(sim.settlements().size() == 3, "two outposts and the village (%d)" % sim.settlements().size())
	var gone: Vector2 = sim.merge_settlements(0.0)
	check(gone == a, "the outpost with fewer people is taken in (%s)" % str(gone))
	check(sim.settlements().size() == 2 and not a in sim.settlements(), "they are one settlement now")
	check(movers[0].home == b and sim.people_of(b).size() == 3, "its families make the other their home (%d)" % sim.people_of(b).size())
	check(sim.merge_settlements(float(M["every"])) == Vector2.INF, "a settlement far from the village stays its own")
	check(sim.merge_into(D.VILLAGE, b) == Vector2.INF, "the home village is never taken in")
	# Built-up ground that meets merges them, however far the centres
	var hut = sim.add_structure("hut", b + (D.VILLAGE - b) * 0.5, true)
	var spread_v: float = sim.spread_of(D.VILLAGE)
	check(sim.spread_of(b) >= b.distance_to(hut.pos) or spread_v >= D.VILLAGE.distance_to(hut.pos), "a building between them spreads one of them")
	for i in range(1, 25): sim.add_structure("hut", b + (D.VILLAGE - b) * (i / 25.0), true) # (a row of homes the whole way, closer than merge.gap)
	var gaps: bool = D.VILLAGE.distance_to(b) < sim.spread_of(D.VILLAGE) + sim.spread_of(b) + float(M["gap"])
	check(gaps, "their built-up ground meets (%d apart, spreads %d + %d)" % [D.VILLAGE.distance_to(b), sim.spread_of(D.VILLAGE), sim.spread_of(b)])
	check(sim.merge_settlements(float(M["every"])) == b, "when their ground meets, the outpost joins the village")
	check(sim.settlements() == [D.VILLAGE] and sim.people_of(D.VILLAGE).size() == sim.living().size(), "and everyone lives in the village")
	check(sim.check_invariants().is_empty(), "nothing is broken (%s)" % str(sim.check_invariants()))
	# Outposts founded one after another, when the map's sites are all claimed, aren't taken in at once
	var sim2 = _new_sim()
	for k in 5:
		var c := E.Contract.new()
		c.id = sim2.uid(); c.kind = "settle"; c.status = "done"; c.site = sim2.contracts.next_site()
		sim2.contracts.list.append(c)
	check(sim2.merge_settlements(0.0) == Vector2.INF and sim2.settlements().size() == 6, "new outposts are placed clear of each other (%d settlements)" % sim2.settlements().size())

func test_owned_goods() -> void:
	print("\n== Owned goods ==")
	var sim = _new_sim()
	sim.techs["tools"] = true
	sim.techs["hide"] = true
	var grown: Array = sim.living().filter(func(u): return u.role == "")
	for u in sim.living(): sim.fam.of(u).goods = {}
	sim.stock["tools"] = 3.0
	sim.soc._hand_out()
	var with_tools: Array = grown.filter(func(u): return float(sim.fam.of(u).goods.get("tools", 0.0)) >= 1.0)
	check(with_tools.size() == 3 and sim.stock["tools"] < 1.0, "a band shares what is in store: three tools to three people (%d)" % with_tools.size())
	check(sim.living().filter(func(u): return u.role == "child").all(func(u): return float(sim.fam.of(u).goods.get("tools", 0.0)) == 0.0), "tools go to grown-ups")
	check(absf(sim.soc.coverage_of("tools") - minf(1.0, 3.0 / sim.soc.good_target("tools"))) < 1e-4 and sim.soc.coverage_of("tools") > 0.0, "the tribe's coverage counts what is owned")
	var a = with_tools[0]
	var b = grown.filter(func(u): return not u in with_tools)[0]
	check(sim.soc.tool_mult_for(a, "wood") > 1.0 and sim.soc.tool_mult_for(b, "wood") == 1.0, "a tool speeds its owner's work, not another's")
	a.job = {"type": "gather", "res": "wood"}
	b.job = {"type": "gather", "res": "wood"}
	var t0: float = float(sim.fam.of(a).goods["tools"])
	var c = with_tools[1]
	c.job = {}
	sim.soc._wear_t = 0.0
	sim.soc.tick(D.DAY_LEN * 0.5)
	check(float(sim.fam.of(a).goods["tools"]) < t0 and float(sim.fam.of(c).goods["tools"]) == 1.0, "a tool wears at the work it serves, not when idle")
	# the price of a tool: a whole tool's gain to the next at the work who lacks one
	for u in sim.living():
		sim.fam.of(u).goods = {}
		u.job = {}
	for u in grown.slice(0, 3): u.job = {"type": "gather", "res": "wood"}
	sim.fam.of(grown[0]).goods = {"tools": 1.0}
	sim.soc._cache_needy_t = -100.0
	sim.soc._cache_needy = {}
	check(sim.soc.needy("tools").size() == 2, "two at the work lack a tool")
	check(absf(sim.soc.next_gain("tools", 0.0, 1.0) - 1.0) < 1e-6 and absf(sim.soc.next_gain("tools", 0.0, 3.0) - 2.0) < 1e-6, "a piece gains a whole tool's worth to the next who lacks one, as many as lack one")
	check(sim.soc.next_gain("tools", 2.0, 1.0) == 0.0, "nothing once those in store and being made reach them all")
	# cloth against the cold
	sim.fam.of(a).goods["cloth"] = 1.0
	sim.fam.of(b).goods.erase("cloth")
	check(sim.soc.cold_mult_for(a) < sim.soc.cold_mult_for(b), "cloth keeps its wearer warmer, not another")
	# with a share kept, a household pays for what it gets, or goes without
	var S: Dictionary = sim.soc.S.duplicate(true)
	S["households"]["keep"]["band"] = 0.5
	sim.soc.S = S
	for u in sim.living(): sim.fam.of(u).goods = {}
	for u in sim.living(): sim.fam.of(u).purse = 0.0
	var rich = grown[2]
	sim.fam.of(rich).purse = 100.0
	sim.soc.public_purse = 0.0
	sim.stock["cloth"] = 2.0
	sim.soc._hand_out()
	var cost: float = sim.soc.price_of("cloth") * 0.5
	check(float(sim.fam.of(rich).goods.get("cloth", 0.0)) == 1.0 and absf(sim.fam.of(rich).purse - (100.0 - cost)) < 1e-4 and absf(sim.soc.public_purse - cost) < 1e-4, "who can pay gets it, paying the share they keep (%.1f)" % cost)
	check(grown.filter(func(u): return u != rich and float(sim.fam.of(u).goods.get("cloth", 0.0)) > 0.0).is_empty() and sim.stock["cloth"] >= 1.0, "who can't, goes without, and it stays in store")
	var kid = sim.living().filter(func(u): return u.role == "child")
	if not kid.is_empty():
		var par = sim.unit_by_id(kid[0].parent_id)
		if par != null and not par.dead:
			sim.fam.of(par).purse = 50.0
			sim.soc._hand_out()
			check(float(sim.fam.of(kid[0]).goods.get("cloth", 0.0)) == 1.0 and sim.fam.of(par).purse < 50.0, "a child's cloth is paid for by its parent")
	# the dead's goods go back to the store
	sim.fam.of(rich).goods = {"cloth": 1.0}
	var s0: float = sim.stock["cloth"]
	sim.kill_unit(rich, null)
	sim.soc._hand_out()
	check(sim.fam.of(rich).goods.is_empty() and sim.stock["cloth"] + sim.soc.owned_total("cloth") >= s0 + 1.0 - 1e-6, "what the dead owned goes back to the store")
	check(sim.soc.summary()["households"]["goods"].has("cloth"), "a game master reads who owns what")
	sim.fam.of(a).goods = {"tools": 0.75}
	var data: Dictionary = SaveGame.encode(sim)
	var sim2 = _new_sim()
	SaveGame.decode_into(sim2, data)
	check(absf(float(sim2.fam.of(sim2.unit_by_id(a.id)).goods.get("tools", 0.0)) - 0.75) < 1e-6, "owned goods are saved")

## The marketplace (marketplace.gd, docs/simulation.md §15.6): trade measured as turnover; a
## market laid out and grown by it; makers sell over its stalls by day.
func test_marketplace() -> void:
	print("\n== The marketplace ==")
	var sim = _new_sim()
	sim.techs["pottery"] = true
	var S: Dictionary = sim.soc.S.duplicate(true)
	S["households"]["keep"]["band"] = 0.5 # (households keep a share, so they pay for what they get)
	sim.soc.S = S
	var grown: Array = sim.living().filter(func(u): return u.role == "")
	for u in sim.living():
		sim.fam.of(u).goods = {}
		sim.fam.of(u).purse = 100.0
	# the trade, measured: what households pay for what the stores hand out
	check(not sim.story.holds({"trade_above": 1.0}), "no trade yet: trade_above does not hold")
	sim.mkt.update(0.0)
	sim.stock["pots"] = 3.0
	sim.soc._hand_out()
	var paid: float = sim.soc.price_of("pots") * 0.5 * 3.0
	check(absf(sim.mkt.today - paid) < 1e-4 and float(sim.mkt.sold.get("pots", 0.0)) == 3.0, "three pots handed out and paid for are the day's trade (%.2f)" % sim.mkt.today)
	check(sim.story.holds({"trade_above": paid * 0.5}) and not sim.story.holds({"trade_above": paid * 1000.0}), "trade_above reads the trade a day")
	check(not sim.story.holds({"trade_above": "lots"}), "a malformed trade_above never holds")
	sim.time += D.DAY_LEN
	sim.mkt.update(0.0)
	check(sim.mkt.turnover > 0.0 and sim.mkt.today == 0.0 and float(sim.mkt.sold_last.get("pots", 0.0)) == 3.0, "a new day folds the day's trade into the turnover")
	# one market, grown rather than doubled
	check(sim.soc.build_price({"structure": "market"}) > 0.0, "the plan prices a first market")
	sim.stock["wood"] = 200.0
	sim.soc.public_purse = 1000.0
	sim.mkt.turnover = 1.0
	check(not sim.improve.wanted().any(func(r): return r.get("structure", "") == "market" and not r.has("upgrade")), "with little trade the planner wants no market")
	sim.mkt.turnover = 1000.0
	check(sim.improve.wanted().any(func(r): return r.get("structure", "") == "market" and not r.has("upgrade")), "with trade enough the planner lays out a market")
	var p: Vector2 = sim.improve.spot("market", "village")
	check(p != Vector2.INF, "the planner finds the market a place on the plaza")
	var m = sim.add_structure("market", p, true)
	sim.buildings_changed()
	check(sim.soc.build_price({"structure": "market"}) == 0.0, "with one standing, a second is not wanted")
	check(sim.soc.build_price({"upgrade": "market", "structure": "market_square"}) > 0.0, "but growing it is")
	check(sim.upgrades_for(m).any(func(o): return o["to"] == "market_square"), "a market grows into a market square")
	sim.stock["stone"] = 100.0
	check(sim.improve.wanted().any(func(r): return r.get("upgrade", "") == "market"), "with trade enough the planner grows it")
	sim.mkt.turnover = 1.0
	check(not sim.improve.wanted().any(func(r): return r.get("upgrade", "") == "market"), "and not with little")
	sim.mkt.turnover = 20.0
	check(sim.soc.build_price({"upgrade": "market", "structure": "market_square"}) == 0.0, "nor while the market carries the trade it has")
	sim.mkt.turnover = 1000.0
	# a maker with no workshop takes a stall by day
	var maker = grown[0]
	sim.stock["wood"] = 50.0
	check(sim.mkt.stall_for(maker) == m, "a free stall at the market for a maker")
	check(sim.soc.assign_craft(maker, "pots") and int(maker.job["struct_id"]) == m.id, "a maker with no workshop works at the market's stall")
	var mf = sim.fam.of(maker)
	for u in sim.living(): sim.fam.of(u).goods = {}
	sim.fam.of(maker).goods = {"pots": 5.0} # (the maker's own family has what it wants: it doesn't buy its own)
	var p0: float = mf.purse
	var pub0: float = sim.soc.public_purse
	var st0: float = float(sim.stock.get("pots", 0.0))
	var buyer = sim.soc.buyer_for("pots", sim.soc.price_of("pots") * 0.5, mf)
	check(buyer != null and sim.fam.of(buyer) != mf, "a buyer is found, not of the maker's own family")
	var bf = sim.fam.of(buyer)
	var b0: float = bf.purse
	check(sim.mkt.sell(maker, "pots", m), "a piece made at the stall is sold there")
	var price: float = sim.soc.price_of("pots") * 0.5
	var dues: float = price * float(D.STRUCTURES["market"]["market"]["dues"])
	check(absf(mf.purse - (p0 + price - dues)) < 1e-4 and absf(bf.purse - (b0 - price)) < 1e-4 and absf(sim.soc.public_purse - (pub0 + dues)) < 1e-4, "the buyer pays the maker's family; the dues go to the commons")
	check(float(bf.goods.get("pots", 0.0)) == 1.0 and float(sim.stock.get("pots", 0.0)) == st0, "the buyer has the piece; the stores never held it")
	for u in sim.living(): sim.fam.of(u).purse = 0.0
	check(not sim.mkt.sell(maker, "pots", m), "with no buyer who can pay, nothing is sold (it goes to the stores)")
	# the stall works a little faster, and closes at night
	maker.inside = m.id
	maker.pos = m.pos
	maker.job = {"type": "craft", "good": "pots", "struct_id": m.id, "t": 0.0}
	sim.soc.do_craft(maker, maker.job, 1.0)
	var at_stall: float = float(maker.job["t"])
	var hut = sim.own_hut(maker)
	if hut != null:
		maker.inside = hut.id
		maker.job = {"type": "craft", "good": "pots", "struct_id": hut.id, "t": 0.0}
		sim.soc.do_craft(maker, maker.job, 1.0)
		check(at_stall > float(maker.job["t"]) * 1.1, "work at a stall goes faster than at home (%.3f / %.3f)" % [at_stall, float(maker.job["t"])])
	sim.time = floor(sim.time / D.DAY_LEN) * D.DAY_LEN + D.DAY_LEN * 0.85
	check(sim.rest_time() and sim.mkt.stall_for(maker) == null, "the stalls close at night")
	maker.inside = m.id
	maker.job = {"type": "craft", "good": "pots", "struct_id": m.id, "t": 0.0}
	sim.soc.do_craft(maker, maker.job, 1.0)
	check(maker.job.is_empty() and maker.inside < 0, "at nightfall the stallholder leaves the stall")
	check(sim.mkt.crowd(m) == 0, "no shoppers drawn at night")
	var sm: Dictionary = sim.soc.summary()["marketplace"]
	check(sm["markets"].size() == 1 and sm.has("turnover") and sm.has("sold_yesterday"), "a game master reads the market")
	var data: Dictionary = SaveGame.encode(sim)
	var sim2 = _new_sim()
	SaveGame.decode_into(sim2, data)
	check(absf(sim2.mkt.turnover - sim.mkt.turnover) < 1e-6, "the turnover is saved")

## Households stage 5 (society.md §14.32): what inequality does: envy, order, disputes,
## patronage.
func test_consequences() -> void:
	print("\n== Households, stage 5: the consequences ==")
	var sim = _new_sim()
	var grown: Array = sim.living().filter(func(u): return u.role == "")
	check(sim.soc.spread_gini() == 0.0 and sim.soc.envy(grown[0]) == 0.0, "a band keeps nothing: no envy")
	var S: Dictionary = sim.soc.S.duplicate(true)
	S["households"]["keep"]["band"] = 0.5
	S["consequences"]["dispute"]["min_pop"] = 1
	sim.soc.S = S
	var m0: float = sim.soc.mood_term()
	var o0: float = sim.soc.order_demand_hands()
	for u in grown: sim.fam.of(u).purse = 1.0
	var rich = grown[0]
	var poor = grown[1]
	sim.fam.of(rich).purse = 500.0
	sim.fam.of(poor).purse = 0.0
	sim.soc._cache_spread_t = -10.0
	sim.soc._cache_order_t = -10.0
	check(sim.soc.spread_gini() > 0.5, "one rich family among poor ones: a wide spread (%.2f)" % sim.soc.spread_gini())
	check(sim.soc.envy(poor) > sim.soc.envy(grown[2]) and sim.soc.envy(rich) == 0.0, "the poorest envy most, the rich not at all")
	check(sim.life.morale_target(poor) < sim.life.morale_target(rich) or sim.life.morale_target(poor) == 0.0, "envy weighs on the poor family's spirits")
	check(sim.soc.mood_term() < m0, "the spread weighs on the tribe's mood")
	var og: float = 1.0 + float(S["consequences"]["order"]) * sim.soc.spread_gini()
	check(absf(sim.soc.order_demand_hands() - o0 * og) < 1e-6 and og > 1.5, "and watching work needs more hands, by the spread (x%.2f)" % og)
	# the dispute
	sim.soc._dispute_t = 99.0
	sim.soc._disputes(0.0)
	check(sim.soc.pending == "dispute", "the households grumble to the Council")
	var view: Dictionary = sim.event_def("dispute")
	check(str(view.get("text", "")).contains(sim.tr(rich.name)) and str(view.get("text", "")).contains(sim.tr(poor.name)), "naming the richest and the poorest family")
	sim.soc.public_purse = 1000.0
	var p0: float = sim.fam.of(poor).purse
	sim.soc.pending = ""
	sim.resolve_event("dispute", 0)
	check(sim.soc.public_purse < 1000.0 and sim.fam.of(poor).purse > p0, "sharing out the commons' purse gives the poorer families a share (%.0f)" % sim.fam.of(poor).purse)
	check(sim.soc.dispute_day == sim.day(), "and the grumbling waits some days before it comes again")
	# patronage
	for u in grown: sim.fam.of(u).purse = 0.0
	sim.fam.of(rich).purse = 500.0
	rich.skills["craft"]["lv"] = 8
	var app = grown[3]
	app.skills["craft"]["lv"] = 1
	for u in grown:
		if u != rich and u != app: sim.fam.of(u).purse = 5.0
	S["consequences"]["patronage"]["per_people"] = 1
	sim.soc.patrons = {}
	sim.soc._patron_t = 999.0
	sim.soc._patronage(0.0)
	check(int(sim.soc.patrons.get(app.id, -1)) == rich.id or sim.soc.patrons.values().has(rich.id), "a rich master takes the poorest without a master as apprentice (%s)" % str(sim.soc.patrons))
	var pupil = sim.unit_by_id(int(sim.soc.patrons.keys()[0])) if not sim.soc.patrons.is_empty() else null
	if pupil:
		var pp: float = sim.fam.of(pupil).purse
		var xp0: float = float(pupil.skills[sim.soc._best_skill(rich)]["xp"]) + 100.0 * pupil.lv(sim.soc._best_skill(rich))
		sim.soc._patronage(D.DAY_LEN)
		check(sim.fam.of(pupil).purse > pp and sim.fam.of(rich).purse < 500.0, "the master pays the apprentice's keep")
		check(float(pupil.skills[sim.soc._best_skill(rich)]["xp"]) + 100.0 * pupil.lv(sim.soc._best_skill(rich)) > xp0, "and teaches them")

## Methods found by necessity (vision_plan.md phase 2, society.md §14.33): practice toward a
## method teaches more while the need it relaxes is short; new methods past bronze are data.
func test_necessity() -> void:
	print("\n== Methods found by necessity ==")
	var sim = _new_sim()
	var farming: Dictionary = sim.evo.tech_def("farming")
	check(str(farming.get("relaxes", "")) == "food", "farming relaxes food")
	sim.FOOD_STORE_BASE = 100000 # (room to keep it)
	sim.stock["food"] = 5000.0
	sim.soc._cache_short_t = -10.0
	sim.soc._cache_secure_t = -100.0
	var full: float = sim.soc.necessity(farming)
	sim.stock["food"] = 0.0
	sim.soc._cache_short_t = -10.0
	sim.soc._cache_secure_t = -100.0
	var hungry: float = sim.soc.necessity(farming)
	check(hungry > full and hungry <= 1.0 + float(sim.soc.S["methods"]["necessity"]), "a hungry tribe learns farming faster (x%.2f against x%.2f)" % [hungry, full])
	var u = sim.living().filter(func(o): return o.role == "")[0]
	sim.techs["fire"] = true # (farming's first method)
	var i0: float = float(sim.evo.insight["farming"])
	sim.evo.practice(u, "berry", 10.0)
	var hungry_pts: float = float(sim.evo.insight["farming"]) - i0
	sim.stock["food"] = 5000.0
	sim.soc._cache_short_t = -10.0
	sim.soc._cache_secure_t = -100.0
	i0 = float(sim.evo.insight["farming"])
	sim.evo.practice(u, "berry", 10.0)
	check(hungry_pts > float(sim.evo.insight["farming"]) - i0, "the same foraging teaches more of it while food is short")
	check(sim.soc.summary()["shortfalls"].has("order"), "a game master reads what is short")
	# the ladder past bronze, as data
	for id in ["tallies", "plough", "law"]: check(not sim.evo.tech_def(id).is_empty(), "%s is a method" % id)
	var y0: float = sim.inv.mul("yield", "farm_plot")
	sim.techs["plough"] = true
	sim.inv._cache_fx_sig = []
	check(sim.inv.mul("yield", "farm_plot") > y0 * 1.3, "the plough makes fields yield more")
	for i in 40: sim.folk.add_family(1)
	sim.soc._cache_order_t = -10.0
	var o0: float = sim.soc.order_demand_hands()
	sim.techs["tallies"] = true
	sim.techs["law"] = true
	sim.inv._cache_fx_sig = []
	check(o0 <= 0.0 or sim.soc.order_demand_hands() < o0 * 0.7, "tallies and law make order reach further (%.2f -> %.2f)" % [o0, sim.soc.order_demand_hands()])
	for id in ["writing", "money", "irrigation", "iron", "markets", "state"]: check(not sim.evo.tech_def(id).is_empty(), "%s is a method" % id)
	# money is found by the trade households already do
	var m0: float = float(sim.evo.insight["money"])
	sim.soc.note_trade(u, 10.0)
	check(float(sim.evo.insight["money"]) > m0, "worth changing hands teaches money")
	sim.evo.forbid = ["money"]
	m0 = float(sim.evo.insight["money"])
	sim.soc.note_trade(u, 10.0)
	sim.evo.breakthrough("money", u)
	check(float(sim.evo.insight["money"]) == m0 and not sim.has_tech("money"), "a forbidden method is not found (a measure's control)")
	sim.evo.forbid = []
	var q0: Dictionary = sim.folk.quote(sim.rivals.clans.keys()[0], "wood", 40)
	sim.techs["money"] = true
	sim.techs["markets"] = true
	sim.inv._cache_fx_sig = []
	check(sim.inv.mul("venture") > 1.5 and sim.inv.mul("trade") > 1.4, "money and markets: ventures make more, trade fetches more")
	var q1: Dictionary = sim.folk.quote(sim.rivals.clans.keys()[0], "wood", 40)
	check(q0.is_empty() or int(q1.values()[0]) > int(q0.values()[0]), "a clan gives more for the same wood with money (%s -> %s)" % [q0, q1])
	# irrigation spares the fields a drought
	sim.hz.level = "normal"
	sim.hz.weather = "drought"
	var dry: float = sim.hz.food_mult("farm_plot")
	sim.techs["irrigation"] = true
	check(sim.hz.food_mult("farm_plot") > dry, "irrigated fields do not fail in a drought (%.2f -> %.2f)" % [dry, sim.hz.food_mult("farm_plot")])
	sim.hz.level = "off"
	sim.soc._cache_order_t = -10.0
	var o1: float = sim.soc.order_demand_hands()
	sim.techs["writing"] = true
	sim.techs["state"] = true
	sim.inv._cache_fx_sig = []
	sim.soc._cache_order_t = -10.0
	check(o1 <= 0.0 or sim.soc.order_demand_hands() < o1 * 0.6, "writing and the state make order reach further still (%.2f -> %.2f)" % [o1, sim.soc.order_demand_hands()])
	# scouting is priced: the land in reach not yet seen (the finds beyond the fog: tin for bronze)
	var sim2 = _new_sim()
	sim2.soc._cache_explore_t = -100.0
	var ex0: float = sim2.soc.explored_coverage()
	check(ex0 < 1.0 and sim2.soc.weights(false).get("explore", 0.0) > 0.0, "unseen land in reach is worth a scout (%.0f%% seen)" % (ex0 * 100.0))
	var sc = sim2.living().filter(func(o): return o.role == "")[0]
	check(sim2.set_to_work(sc, "explore") and sc.job.get("type", "") == "explore" and sim2.soc.hands_now().get("explore", 0) == 1, "the Steward's verb sends a scout")
	check(sim2.soc.weights(false).get("explore", 0.0) < 0.5 * float(sim2.soc.weights(false).get("food", 1.0)) or sim2.soc.weights(false).get("explore", 0.0) < 1.0, "one scout covers a band's look-out")
	sim2.reveal(D.VILLAGE, 4000.0)
	sim2.soc._cache_explore_t = -100.0
	check(sim2.soc.explored_coverage() >= 0.999 and not sim2.soc.weights(false).has("explore"), "land all seen: no scouting wanted")
	sim2.dispose()
	# roads wait for the town (rules.json improvements: level), a condition a game master can use
	check(not sim.story.holds({"level": "town"}) and sim.story.holds({"level": "band"}) and not sim.story.holds({"level": "nowhere"}), "a level condition reads the village's level")

## Phase 4 (vision_plan): policies that open with institutions, and dilemmas raised by
## conditions on the state rather than a fixed day or size.
func test_state_dilemmas() -> void:
	print("\n== Policies with institutions, dilemmas from the state ==")
	var sim = _new_sim()
	for pid in ["land", "courts", "labour", "markets"]: check(not pid in sim.policy.open_ids(), "%s waits for its method" % pid)
	for t in ["plough", "law", "code", "money"]: sim.techs[t] = true
	for pid in ["land", "courts", "labour", "markets"]: check(pid in sim.policy.open_ids(), "%s opens with its method" % pid)
	var o0: float = sim.inv.mul("order_span")
	check(sim.policy.set_choice("courts", "judges") == "" , "the Council can choose judges")
	sim.policy._take_hold("courts", "judges")
	check(sim.inv.mul("order_span") > o0 * 1.2, "a policy moves a parameter only (order's span x%.2f)" % (sim.inv.mul("order_span") / o0))
	# conditions on the state
	check(sim.story.holds({"policy": {"land": "common"}}) and not sim.story.holds({"policy": {"land": "household"}}), "a condition reads the Council's choice")
	check(sim.story.holds({"short": {}}) and not sim.story.holds({"short": {"food": 2.0}}), "a condition reads what is short")
	check(not sim.story.holds({"gini": 0.99}) and sim.story.holds({"keep_below": 2.0}) and sim.story.holds({"civic_below": 2.0}), "conditions read the purses, the keep and the care for the commons")
	check(not sim.story.holds({"short": "junk"}) and not sim.story.holds({"gini": "x"}), "a malformed condition never holds")
	# a strike when households keep little and care little for the commons
	while sim.living().size() < 40: sim.folk.add_family(6)
	var rl: Dictionary = sim.RULES.duplicate(true)
	sim.RULES = rl
	for e in rl["state_dilemmas"]["list"]:
		if e["id"] == "strike": e["when"] = {"keep_below": 2.0, "civic_below": 2.0, "pop": 35}
	check(sim._state_dilemma() == "strike", "the state raises a strike")
	sim.pending_event = ""
	sim.last_posed_t = -9999.0
	sim.check_events()
	check(sim.pending_event == "strike", "the strike is put to the chieftain")
	var view: Dictionary = sim.event_def("strike")
	check(str(view.get("text", "")).contains("%") == false and view["options"].size() == 3, "its text is filled in from the state")
	sim.resolve_event("strike", 0)
	check(sim.policy.pending.get("tribute", {}).get("choice", "") == "light" or sim.policy.chosen.get("tribute", "") == "light", "lightening the tribute is a policy change")
	check(sim._state_dilemma() != "strike", "and it does not come again at once")
	# overpopulation waits for the food to run short
	check(sim.RULES["triggers"]["overpop"].has("short"), "overpopulation is a condition on the state, not a size alone")
	sim.stock["food"] = 0.0
	sim.soc._cache_short_t = -99.0
	var ev: String = str(sim.event_def("era2").get("text", ""))
	check(not ev.contains("%") and ev.contains(sim.tr(sim.DILEMMAS["era2"]["lacks"]["food"])), "an era's dawn names what the tribe lacks most (%s)" % ev.left(120))
	# succession: the Steward dies, their kin and the ablest may take the seat
	var grown: Array = sim.living().filter(func(u): return u.role == "")
	var holder = grown[0]
	var kin = grown[1]
	kin.parent_id = holder.id
	check(sim.appoint(holder, "steward"), "a Steward is appointed")
	check(not sim.story.holds({"vacant": "any"}), "a filled office is not vacant")
	sim.dismiss("steward")
	check(sim.lost_office() == "", "an office given up is not a succession")
	sim.appoint(holder, "steward")
	sim.kill_unit(holder, null)
	check(sim.lost_office() == "steward" and sim.story.holds({"vacant": "steward"}), "the Steward's death leaves the seat lost")
	check(sim._state_dilemma() == "succession", "the state raises the succession")
	var sv: Dictionary = sim.event_def("succession")
	check(not str(sv.get("text", "")).contains("%") and str(sv["text"]).contains(sim.tr(kin.name)), "it names the kin who would inherit")
	var ranked0: float = sim.evo.culture["ranked"]
	sim.resolve_event("succession", 0)
	check(sim.vice["steward"] == kin.id and kin.title == "Steward", "the blood inherits the seat")
	check(sim.evo.culture["ranked"] > ranked0 and sim.lost_office() == "", "offices in families rank the tribe, and the loss is put to rest")
	sim.kill_unit(kin, null)
	sim.resolve_event("succession", 2)
	check(sim.vice["steward"] == -1 and sim.lost_office() == "", "the Council may leave the seat empty")
	# schism: a large tribe short of spirit, the faithful round a prophet
	var mystics: Array = sim.living().filter(func(u): return u.role == "").slice(0, 3)
	for u in sim.living(): u.traits[0] = "devout" if u in mystics else "cautious"
	for e in rl["state_dilemmas"]["list"]:
		if e["id"] in ["strike", "land_dispute", "founding"]: e["when"] = {"pop": 9999}
		if e["id"] == "schism": e["when"] = {"pop": 1}
	check(sim._state_dilemma() == "schism", "the state raises a schism")
	var n0: int = sim.living().size()
	sim.resolve_event("schism", 2)
	check(mystics.all(func(u): return u.role == "leaving"), "letting them go sends the faithful away (%d of %d)" % [mystics.filter(func(u): return u.role == "leaving").size(), mystics.size()])
	check(sim.living().filter(func(u): return u.role != "leaving").size() == n0 - mystics.size(), "and nobody else")
	sim.dispose()

func homeless_id_for(sim, dwellers: Array):
	return sim.living().filter(func(o): return o.role != "child" and not o in dwellers)[0]

## A tribe whose only want is wood: food, stone, comfort and the rites covered, the woodpile
## empty (the society model prices every need; a test of a woodcutter needs wood to pay best).
func _only_wood_wanted(sim) -> void:
	sim.stock["food"] = 999.0
	sim.stock["stone"] = 999.0
	sim.stock["lore"] = 999.0
	sim.stock[str(sim.soc.S["comfort"]["good"])] = 999.0
	sim.soc.avg_hands["rites"] = 99.0
	sim.soc._cache_explore = 1.0 # (the land in reach all seen: no scouting wanted)
	sim.soc._cache_explore_t = sim.time
	sim.stock["wood"] = 0.0

## How the buildings look (config/looks.json, society.gd building_look()): a family's home by
## its standing among the households and its trade; the public works by how well the tribe
## lives; a band where nobody has a purse looks middling throughout.
func test_building_looks() -> void:
	print("\n== How the buildings look ==")
	var sim = _new_sim()
	var hut = sim.add_structure("hut", D.VILLAGE + Vector2(90, 0))
	sim.complete_structure(hut, null)
	var people: Array = sim.living().filter(func(u): return u.role != "child")
	var o = people[0]
	hut.household = o.id
	for u in people: sim.fam.of(u).purse = 0.0
	check(sim.soc.building_look(hut)["standing"] == 1, "a band sharing all looks middling")
	for u in people: sim.fam.of(u).purse = 20.0
	sim.fam.of(o).purse = 1.0
	sim.soc._cache_mean_worth = [0.0, -10.0]
	check(sim.soc.building_look(hut)["standing"] == 0, "a family far below the mean is poor")
	sim.fam.of(o).purse = 200.0
	sim.soc._cache_mean_worth = [0.0, -10.0]
	check(sim.soc.building_look(hut)["standing"] == 2, "a family far above the mean is well-off")
	sim.fam.of(o).purse = 20.0 * 1.6 * 1.05 # (just past the line on the way down: held by the margin)
	sim.soc._cache_mean_worth = [0.0, -10.0]
	check(sim.soc.building_look(hut)["standing"] == 2, "a standing is held until it is clearly lost")
	check(sim.soc.building_look(hut)["trade"] == "", "no career, no calling: no trade by the door")
	o.calling["potter"] = 50.0
	check(sim.soc.building_look(hut)["trade"] == "potter", "a strong calling shows its trade")
	o.career = "hunter"
	check(sim.soc.building_look(hut)["trade"] == "hunter", "a career shows its trade")
	hut.household = -1
	sim.soc._cache_standard_t = sim.time
	sim.soc._cache_standard = 0.2
	check(sim.soc.building_look(hut)["standing"] == 0, "a home nobody owns shows the commons': run down when the tribe lives badly")
	var gr = sim.add_structure("granary", D.VILLAGE + Vector2(-90, 0))
	sim.complete_structure(gr, null)
	sim.soc._cache_standard = 0.95
	check(sim.soc.building_look(gr)["standing"] == 2, "a public work is grand when the tribe lives well")
	check(sim.soc.building_look(gr)["trade"] == "", "a public work shows no trade")
	var st: Dictionary = sim.soc.summary()["households"]["standing"]
	check(st["civic"] == "grand" and st["homes"].has("poor"), "a game master reads the standings (%s)" % str(st))


func test_war_band() -> void:
	print("\n== A war band of a later age: muster, scout, its hour, feint; our muster and reserve ==")
	var sim = _new_sim()
	sim.scripted_ambush = false
	var W = sim.war
	var id: String = sim.rivals.clans.keys()[0]
	var c: Dictionary = sim.rivals.clans[id]
	c["met"] = true
	c["relation"] = -60.0
	# the doctrine follows the age, the clan's or ours less one
	c["era"] = 1
	sim.evo.era = 1
	check(W.doctrine_for(c)["id"] == "rush", "the first age rushes the camp")
	sim.evo.era = 3
	check(W.doctrine_for(c)["id"] == "raid", "a clan at war with a tribe of the third age learns the planned raid")
	c["era"] = 3
	check(W.doctrine_for(c)["id"] == "war", "a clan of the third age makes war with feints")
	# a first-age band rushes as before: no band, the old alert
	c["era"] = 1
	sim.evo.era = 1
	c["warriors"] = 3
	sim.rivals.launch_raid(c)
	check(W.bands.is_empty() and sim.predators.filter(func(p): return p.clan == id and p.raid).size() == 3, "a first-age band marches straight on")
	sim.predators.clear()
	# a planned raid: unseen at first, it draws up short of the village and sends a scout
	c["era"] = 2
	sim.evo.era = 2
	c["warriors"] = 5
	var a0: int = sim.alerts.size()
	sim.fog_enabled = true
	sim.rivals.launch_raid(c)
	check(W.bands.size() == 1, "the band is one operation")
	var b: Dictionary = W.bands[0]
	check(b["phase"] == "muster" and b["scout"] == "out" and int(b["scout_id"]) >= 0, "it musters and sends a scout (%s, %s)" % [b["phase"], b["scout"]])
	check(sim.alerts.size() == a0, "the tribe isn't told of a band it hasn't seen")
	var stage: Vector2 = b["stage"]
	check(stage.distance_to(b["target"]) <= float(W.C["stage_dist"]) + 1.0 and stage.distance_to(b["target"]) > 200.0 and not D.is_water(stage), "the staging point is short of the target, on land (%.0f)" % stage.distance_to(b["target"]))
	var p0: E.Predator = sim.predators.filter(func(p): return p.clan == id and not p.scout)[0]
	var d0: float = p0.pos.distance_to(stage)
	_run(sim, 3.0)
	check(p0.pos.distance_to(stage) < d0 and b["phase"] == "muster", "the band marches to its muster, not on the village")
	# a War Chief; the band is seen: the tribe is told, the hands it is worth draw up between it and the village
	var chief = sim.living().filter(func(u): return u.role == "")[0]
	sim.appoint(chief, "warchief")
	for u in sim.living(): u.pos = D.VILLAGE + Vector2(randf_range(-80, 80), randf_range(-60, 60))
	for p in W.alive(b): p.pos = _slot_of(W, b, p) # (drawn up, the scout too: it's back)
	b["scout"] = "done"
	for p in W.alive(b): p.scout = false
	sim.fog_enabled = false
	W._t = 0.0
	W.update(0.05)
	check(b["warned"] and sim.alerts.size() > a0, "seen, the band is announced")
	check(not b["guards"].is_empty(), "the War Chief draws up a line (%d)" % b["guards"].size())
	var g = sim.unit_by_id(b["guards"][0])
	check(g.job.get("type", "") == "move" and g.job.get("hold", false) and int(g.job.get("muster", -1)) == int(b["id"]), "they hold a post")
	var post: Vector2 = g.job["to"]
	check(post.distance_to(stage) < D.VILLAGE.distance_to(stage), "the line stands between the band and the village")
	check(not b["reserve"].is_empty(), "in the second age a reserve stays at the stores (%d)" % b["reserve"].size())
	# it waits for its hour (dawn), then strikes; the line falls on it when it comes
	check(b["phase"] in ["wait", "muster"], "it waits for its hour (%s)" % b["phase"])
	b["phase"] = "wait"
	b["t"] = sim.time - 1000.0
	W.update(0.05)
	check(b["phase"] == "fight", "past its hour it strikes")
	for p in W.alive(b): p.pos = post + Vector2(30, 0)
	W._t = 0.0
	W.update(0.05)
	check(g.job.get("type", "") == "attack", "the line falls on the band as it comes")
	# beaten, it leaves together
	var ps: Array = W.alive(b)
	for i in ceili(ps.size() * 0.5): ps[i].dead = true
	W.update(0.05)
	check(W.alive(b).all(func(p): return p.fleeing), "half of it fallen, the band breaks and runs together")
	sim.predators.clear()
	W.bands.clear()
	# a scout killed: the band comes blind, at once
	sim.fog_enabled = true
	c["warriors"] = 5
	sim.rivals.launch_raid(c)
	b = W.bands[0]
	sim.pred_by_id(int(b["scout_id"])).dead = true
	W.update(0.05)
	check(b["phase"] == "fight" and b["scout"] == "lost", "its scout killed, the band strikes blind (%s)" % b["phase"])
	sim.predators.clear()
	W.bands.clear()
	# a scout that finds us ready: the band turns back
	c["warriors"] = 3
	sim.rivals.launch_raid(c)
	b = W.bands[0]
	for p in W.alive(b):
		p.pos = _slot_of(W, b, p)
		p.scout = false
	b["scout"] = "done"
	var unready: float = W.odds(b)
	sim.fog_enabled = false
	W._t = 0.0
	W.update(0.05)
	check(not b["guards"].is_empty() and W.odds(b) < unready, "our line drawn up, its chance falls (%.2f -> %.2f): no surprise left" % [unready, W.odds(b)])
	check(b["phase"] == "over" and W.alive(b).all(func(p): return p.fleeing), "they saw our spears and turned back (%.2f)" % W.odds(b))
	W.update(0.05)
	check(W.bands.is_empty() and sim.unit_by_id(b["guards"][0] if not b["guards"].is_empty() else chief.id).job.get("muster", -1) == -1, "the line goes back to work")
	sim.predators.clear()
	W.bands.clear()
	sim.fog_enabled = true
	# the third age: a share falls on an outlying building first, the main body on the stores
	c["era"] = 3
	sim.evo.era = 3
	c["warriors"] = 6
	sim.rivals.launch_raid(c)
	b = W.bands[0]
	var dir: Vector2 = (b["stage"] - b["target"]).normalized()
	var field = sim.add_structure("farm_plot", sim.dry_spot(b["target"] + dir.rotated(0.9) * 380.0), true)
	var gran = sim.add_structure("granary", sim.dry_spot(D.VILLAGE + dir * -60.0), true)
	sim.buildings_changed()
	for p in W.alive(b):
		p.pos = _slot_of(W, b, p)
		p.scout = false
	b["scout"] = "done"
	c["strength"] = 3.0 # (a band that likes its chances)
	for p in W.alive(b):
		p.hp = 300.0
		p.max_hp = 300.0
	W.update(0.05)
	check(int(b["aim_id"]) == gran.id, "scouted, it goes for our granary")
	b["t"] = sim.time - 1000.0
	W.update(0.05)
	check(b["phase"] == "feint" and not b["feint_ids"].is_empty(), "a share of it strikes the field first (%s)" % b["phase"])
	var f: E.Predator = sim.pred_by_id(b["feint_ids"][0])
	check(f.goal.distance_to(field.pos) < 80.0 and f.aim_id == field.id, "at the field")
	b["t"] = sim.time - 1000.0
	W.update(0.05)
	check(b["phase"] == "fight" and W.alive(b).any(func(p): return not p.id in b["feint_ids"] and p.aim_id == gran.id), "then the main body falls on the stores")
	# spoils taken back from a raider who falls with them
	var w: E.Predator = W.alive(b)[0]
	sim.stock["food"] = 100.0
	sim.rivals.steal(w)
	var left: float = sim.stock["food"]
	sim.damage_pred(w, 9999.0, chief, false)
	check(is_equal_approx(sim.stock["food"], 100.0) and left < 100.0, "the food is taken back when the thief falls (%.0f -> %.0f)" % [left, sim.stock["food"]])
	check(sim.war.summary()["bands"].size() == 1, "a game master sees the band")
	# a band in the field survives a save
	var data: Dictionary = preload("res://scripts/save_game.gd").encode(sim)
	var s2 = _new_sim()
	preload("res://scripts/save_game.gd").decode_into(s2, data)
	var b2: Dictionary = s2.war.bands[0] if not s2.war.bands.is_empty() else {}
	check(not b2.is_empty() and b2["phase"] == b["phase"] and b2["stage"] == b["stage"] and s2.war.alive(b2).size() == W.alive(b).size(), "a band in the field is saved and loaded")
	sim.dispose()

func _slot_of(W, b: Dictionary, p) -> Vector2:
	return W._slot(b, p)

func test_battle_rules() -> void:
	print("\n== A battle: sides, groups, morale with its cap and shocks, resolve, breaking, stepping back, rallying ==")
	var sim = _new_sim()
	sim.scripted_ambush = false
	var B = sim.battle
	for a in ["ours", "clan:x", "band:1"]:
		for b in ["ours", "clan:x", "band:1"]:
			check(B.hostile(a, b) == B.hostile(b, a), "hostile() is symmetric (%s, %s)" % [a, b])
	check(B.hostile("ours", "clan:x") and not B.hostile("clan:x", "band:1") and not B.hostile("ours", "ours"), "ours against a clan; clans not against each other")
	var u = sim.living().filter(func(x): return x.role == "")[0]
	var c: Dictionary = sim.rivals.clans.values()[0]
	check(B.blow_mult(u, u) == 1.0 and B.room(u, u) and B.may_strike(u, u), "outside a battle a blow is the old blow")
	var w = sim.rivals._spawn(c, "warrior")
	w.pos = u.pos + Vector2(40, 0)
	w.raid = true
	w.raid_t = 999.0
	w.goal = u.pos
	sim.assign_attack(u, w)
	sim.tick(0.05)
	check(B.battles.size() == 1 and B.has(u) and B.has(w), "a fight between our people and a raider is a battle")
	var bt: Dictionary = B.battles[0]
	check(bt["sides"].size() == 2 and bt["groups"].size() == 2, "two sides, a group each")
	var g: Dictionary = bt["groups"].filter(func(x): return x["side"] == "ours")[0]
	var sd: Dictionary = bt["sides"].filter(func(x): return x["key"] == "ours")[0]
	# resolve is worked out from the counters
	sd["B"] = 1.0
	sd["F"] = 1
	sd["n0"] = 4
	check(absf(B.resolve(sd) - (1.0 - 0.25 - 0.6 * 0.25)) < 1e-6, "resolve = start - per_break x breaks - loss x fallen share (%.3f)" % B.resolve(sd))
	sd["B"] = 0.0
	sd["F"] = 0
	sd["n0"] = 1
	# losses are paid at most max_drop_s a second; a shock at once
	g["morale"] = 0.7
	g["mult"] = 1.0
	g["cohesion"] = 1.0
	B._loss(g, "fall", 0.5)
	B._morale(bt, g, 0.05)
	check(0.7 - float(g["morale"]) <= float(B.C["morale"]["max_drop_s"]) * 0.05 + 1e-6, "a big loss is paid slowly (%.3f)" % (0.7 - float(g["morale"])))
	g["pending"] = []
	var m0 := float(g["morale"])
	B._loss(g, "leader_fall", 0.15)
	check(absf(m0 - float(g["morale"]) - 0.15) < 1e-6, "a shock is paid at once")
	# a ragged group loses more
	g["cohesion"] = 0.0
	m0 = float(g["morale"])
	B._loss(g, "leader_fall", 0.1)
	check(m0 - float(g["morale"]) > 0.1 + 1e-6, "a ragged group's losses count more")
	# stepping back: badly hurt, out of the fight but in the group; back in when well enough
	g["cohesion"] = 1.0
	g["morale"] = 0.8
	u.hp = u.max_hp * 0.1
	B._nerve(bt, g)
	check(B.state_of(u) == "back", "badly hurt, they step back")
	u.hp = u.max_hp
	B._nerve(bt, g)
	check(B.state_of(u) == "in", "well again, they come back in")
	g["morale"] = 0.32
	B._nerve(bt, g)
	var st: String = B.state_of(u)
	g["morale"] = 0.8
	B._nerve(bt, g)
	check(st in ["in", "back"] and B.state_of(u) == "in", "nerve decides it, with a margin")
	# breaking: the largest cause, the side's break count, the free blow
	g["losses"] = [[sim.time, "outnumbered", 0.2], [sim.time, "fall", 0.1]]
	g["morale"] = 0.1
	B._group_state(bt, g, 0.05)
	check(g["state"] == "broken" and g["broke_why"] == "outnumbered", "below break_at it breaks, and says why (%s)" % g["broke_why"])
	check(float(sd["B"]) >= 1.0 and B.state_of(u) == "routed", "a break counts against the side; they run")
	check(B.blow_mult(w, u) == float(B.C["morale"]["free_blow"]), "a blow on one running is the free blow")
	var lm := float(g["morale"])
	B._loss(g, "fall", 0.3)
	check(float(g["morale"]) == lm, "a broken group takes no more losses")
	# rallying: clear of the enemy at its anchor it forms again, at its threshold
	w.pos = Vector2(-5000, -5000)
	u.pos = sd["anchor"]
	for i in 400:
		B._group_state(bt, g, 0.05)
		if g["state"] == "formed": break
	check(g["state"] == "formed" and int(g["rallies"]) == 1 and absf(float(g["morale"]) - float(B.C["rally"]["rally_at"])) < 1e-6, "it rallies at its threshold (%s, %d)" % [g["state"], g["rallies"]])
	check(B.state_of(u) == "in", "the routed rejoin at the anchor with no enemy near")
	check(not B.summary()["battles"].is_empty(), "a game master can read the battle")
	# standing off out of reach: a fight still going holds the battle, a stalled one ends it
	var apart := (float(B.C["engage_r"]) + float(B.C["leave_r"])) / 2.0 # (too far to pick a foe, too near to wander off)
	w.pos = u.pos + Vector2(apart, 0)
	bt["blow_t"] = sim.time
	check(not B._over(bt), "sides a little apart in a fight still being fought: the battle goes on")
	bt["blow_t"] = sim.time - float(B.C["stall_secs"])
	check(B._over(bt), "no blow for stall_secs and nobody within engage_r: the battle is over (a pack rallied out of reach no longer holds the field)")
	w.pos = u.pos + Vector2(float(B.C["engage_r"]) * 0.5, 0)
	check(not B._over(bt), "stalled, but the sides within engage_r: it goes on")

func test_battle_model() -> void:
	print("\n== Battles played out (the lab's bench): invariants, an end, the same fight from the same seed ==")
	var Bench = load("res://tools/battle_bench.gd")
	var r1: Dictionary = Bench.fight({"seed": 3, "ours": 6, "theirs": 6, "their_leader": false})
	check(r1["ended"], "the battle ends (%.0f s)" % r1["secs"])
	check(r1["errors"].is_empty(), "no invariant breached (%s)" % [r1["errors"].slice(0, 3)])
	check(r1["moments"] >= 2 and r1["events"][0].begins_with("begins"), "it has its moments (%d)" % r1["moments"])
	var r2: Dictionary = Bench.fight({"seed": 3, "ours": 6, "theirs": 6, "their_leader": false})
	check(r1["events"] == r2["events"] and r1["ours_dead"] == r2["ours_dead"] and r1["theirs_dead"] == r2["theirs_dead"], "the same seed fights the same battle")
	var r3: Dictionary = Bench.fight({"seed": 5, "ours": 10, "theirs": 10, "split": true, "focus": true, "their_leader": false, "chief": true})
	check(r3["ended"] and r3["errors"].is_empty(), "a bigger battle with a War Chief ends with no breach (%s)" % [r3["errors"].slice(0, 3)])
	check(r3["groups_ours"] >= 2, "our people stood as two groups (%d)" % r3["groups_ours"])
	var r4: Dictionary = Bench.fight({"seed": 4, "mirror": true, "ours": 6, "theirs": 6, "their_leader": false, "formation": {"ours": "line", "clan": "line"}})
	check(r4["ended"] and r4["errors"].is_empty(), "two clans' lines fight it out to an end with no breach (%s)" % [r4["errors"].slice(0, 3)])
	check(r4["slot_n"] > 0 and float(r4["slot_off"]) / float(r4["slot_n"]) < 0.15, "a line strikes from its slots: the fronts stay fronts (%d of %d off their slot)" % [r4["slot_off"], r4["slot_n"]])

func test_battle_melee() -> void:
	print("\n== The melee of a battle: the blow contract, places round a foe, flanking, stagger, lines and slots ==")
	var sim = _new_sim()
	sim.scripted_ambush = false
	var B = sim.battle
	var u = sim.living().filter(func(x): return x.role == "")[0]
	var c: Dictionary = sim.rivals.clans.values()[0]
	sim.predators.clear()
	var w = sim.rivals._spawn(c, "warrior")
	w.weapon = "club"
	w.pos = u.pos + Vector2(200, 0)
	# the blow contract: with no battle factor it is the blow every fight deals
	var want: float = sim.unit_atk(u) * sim.armor_mult(w.def)
	check(absf(B.harm(u, w, 1.0) - want) < 1e-4, "a blow outside any formation is the old blow (%.3f = %.3f)" % [B.harm(u, w, 1.0), want])
	var parts: Array = sim.unit_def_parts(u)
	check(absf((float(parts[0]) + float(parts[1])) * float(parts[2]) - sim.unit_def(u)) < 1e-6, "a person's defence is its parts")
	var old_def: float = w.def
	var club_vs: float = B.harm(w, u, 1.0)
	w.weapon = "spear"
	check(B.harm(w, u, 1.0) > club_vs, "a spear's pierce takes off body armour")
	w.def = 0.5
	var spear_vs_bare: float = B.harm(u, w, 1.0)
	check(absf(spear_vs_bare - sim.unit_atk(u) * sim.armor_mult(0.5)) < 1e-4, "pierce never turns armour into a bonus (one against a bare foe is plain)")
	w.def = old_def
	w.weapon = "club"
	check(B.clan_weapon(1) == "club" and B.clan_weapon(2) == "spear" and B.clan_weapon(9) == "axe", "a clan fights with the weapon of its age")
	# a battle, then the places round a foe
	w.raid = true
	w.raid_t = 999.0
	w.goal = u.pos
	w.pos = u.pos + Vector2(60, 0)
	sim.assign_attack(u, w)
	sim.tick(0.05)
	check(B.has(u) and B.has(w), "they meet in a battle")
	check(B.room(u, w) and B._open_place(u, w) >= 0, "a lone foe has a free place")
	var v = sim.living().filter(func(x): return x.role == "" and x != u)[0]
	var bt: Dictionary = B.battles[0]
	var gw: Dictionary = bt["groups"].filter(func(g): return g["side"] != "ours")[0]
	var w2 = sim.rivals._spawn(c, "warrior")
	w2.raid = true
	w2.raid_t = 999.0
	w2.pos = w.pos + (u.pos - w.pos).normalized() * 20.0 # (a friend of the foe stands between it and us)
	B._join(bt, w2)
	var place_from_front: int = B._open_place(u, w)
	check(place_from_front != B._arc(u.pos, w.pos), "a friend standing on the near side closes that side of the foe (place %d)" % place_from_front)
	# flanking: a blow from behind where the struck group faces
	gw["n"] = (u.pos - w.pos).normalized() # (they face us)
	check(not B._flanking(u, w), "a blow from the front is no flank")
	u.pos = w.pos - (u.pos - w.pos).normalized() * 20.0
	check(B._flanking(u, w), "a blow from behind flanks")
	check(B.harm(u, w, 1.0, true) > B.harm(u, w, 1.0, false), "a flanking blow does more")
	# the stagger: it holds back the next blow, never stacking, and not again within its guard
	var fw: Dictionary = B.fighters[w.id]
	fw["sg"] = -1.0
	w.cd = 0.0
	var f_u: Dictionary = B.fighters[u.id]
	f_u["tgt"] = w.id
	f_u["place"] = B._open_place(u, w)
	f_u["melee"] = true
	u.cd = 0.0
	u.pos = w.pos + Vector2(10, 0)
	B._resolve_strikes()
	check(w.cd >= 0.5 - 1e-6, "a club's blow staggers (%.2f)" % w.cd)
	var guard_until: float = float(fw["sg"])
	w.cd = 0.0
	f_u["melee"] = true
	u.cd = 0.0
	B._resolve_strikes()
	check(w.cd < 0.5 and float(fw["sg"]) == guard_until, "not staggered again within the guard")
	# a line: slots, a front rank
	B.force = {"ours": "line"}
	f_u["melee"] = false
	var go: Dictionary = bt["groups"].filter(func(g): return g["side"] == "ours")[0]
	B._join(bt, v)
	go["reslot"] = true
	B._cohesion(bt, go, 0.5, true)
	check(go["formation"] == "line" and go["slots"].size() == go["slot_ids"].size() and go["slots"].size() >= 1, "a line gives its fighters slots (%s, %d)" % [go["formation"], go["slots"].size()])
	check(float(go["cohesion"]) <= float(B._formation(go)["cohesion_max"]) + 1e-6, "cohesion stays within the formation's ceiling")

func test_battle_command() -> void:
	print("\n== Command and ground: three sides, splitting, orders, water and the wall of bodies ==")
	var sim = _new_sim()
	sim.scripted_ambush = false
	var B = sim.battle
	sim.predators.clear()
	var ids: Array = sim.rivals.clans.keys()
	var ca: Dictionary = sim.rivals.clans[ids[0]]
	var cb: Dictionary = sim.rivals.clans[ids[1]]
	B.wars = [["clan:" + ids[0], "clan:" + ids[1]]]
	check(B.hostile("clan:" + ids[0], "clan:" + ids[1]) and B.hostile("clan:" + ids[1], "clan:" + ids[0]), "clans at war fight each other, both ways")
	# three sides on one field: ours, and two clans at war with each other and with us
	var ours: Array = sim.living().filter(func(x): return x.role == "").slice(0, 3)
	var at: Vector2 = ours[0].pos
	var ws: Array = []
	for i in 3:
		for c in [ca, cb]:
			var w = sim.rivals._spawn(c, "warrior")
			w.pos = at + Vector2(randf_range(-60, 60), randf_range(-60, 60))
			w.raid = true
			w.raid_t = 999.0
			w.goal = at
			w.weapon = "club"
			ws.append(w)
	for u in ours: sim.assign_attack(u, ws[0])
	var three := false
	var ally_blow := false
	for k in 400:
		sim.tick(0.05)
		for b in B.battles:
			if b["sides"].size() >= 3: three = true
		for id in B.fighters:
			var f: Dictionary = B.fighters[id]
			var t = B._ent(int(f.get("tgt", -1)))
			if t != null and B.fighters.has(t.id) and not B.hostile(String(f["side"]), String(B.fighters[t.id]["side"])): ally_blow = true
	check(three, "one battle holds three sides")
	check(not ally_blow, "nobody goes for one of their own side")
	B.wars = []
	# a game master's orders
	sim.predators.clear()
	for b in B.battles.duplicate(): B._end(b)
	var w1 = sim.rivals._spawn(ca, "warrior")
	w1.pos = at + Vector2(60, 0)
	w1.raid = true
	w1.raid_t = 999.0
	w1.goal = at
	sim.assign_attack(ours[0], w1)
	sim.tick(0.05)
	check(B.battles.size() == 1, "a new battle")
	var bid: int = int(B.battles[0]["id"])
	check(B.order(bid, "ours", "hold") and B.battles[0]["groups"].filter(func(g): return g["side"] == "ours")[0]["tactic"] == "hold", "a battle order reaches the side")
	check(not B.order(bid, "ours", "dance") and not B.order(bid, "nobody", "hold") and not B.order(9999, "ours", "hold"), "an order outside the whitelist, side or battle is refused")
	# the wall of bodies: no way through a friend of the foe to a place behind it
	var u0 = ours[0]
	var save: Vector2 = u0.pos
	u0.pos = Vector2(50, 0)
	check(B._screened(Vector2(0, 0), Vector2(100, 0), "ours", 16.0), "a fighter standing on the way screens it")
	check(not B._screened(Vector2(0, 40), Vector2(100, 40), "ours", 16.0), "one off the way does not")
	u0.pos = save
	# the ground: no place round a foe stands in deep water
	if not D.FORDS.is_empty():
		var bank: Vector2 = D.shore(D.FORDS[0]["p"] + (D.FORDS[0]["t"] as Vector2) * 200.0, 6.0)
		w1.pos = bank
		var i: int = B._open_place(u0, w1)
		if i >= 0:
			var spot: Vector2 = w1.pos + Vector2.from_angle(float(i) * TAU / float(B._places())) * float(B.C["line"]["file_w"])
			check(not D.is_water(spot), "a place by the river is on land")
	if not D.FORDS.is_empty():
		var mouth: Vector2 = sim.war.ford_mouth(0, D.VILLAGE)
		check(D.ford_at(mouth) == 0 and not D.is_water(mouth) and D.same_side(mouth + ((mouth - (D.FORDS[0]["p"] as Vector2)).normalized()) * 60.0, D.VILLAGE), "the War Chief holds a ford in its mouth, on our side")
	# splitting: two fights of one battle drift apart and become two battles
	for b in B.battles.duplicate(): B._end(b)
	sim.predators.clear()
	var a1 = ours[1]
	var a2 = ours[2]
	var p1 = sim.rivals._spawn(ca, "warrior")
	var p2 = sim.rivals._spawn(ca, "warrior")
	for p in [p1, p2]:
		p.raid = true
		p.raid_t = 999.0
	a1.pos = at
	p1.pos = at + Vector2(30, 0)
	a2.pos = at + Vector2(0, 190)
	p2.pos = at + Vector2(30, 190)
	p1.goal = a1.pos
	p2.goal = a2.pos
	sim.assign_attack(a1, p1)
	sim.assign_attack(a2, p2)
	sim.tick(0.05)
	sim.tick(0.05)
	check(B.battles.size() == 1 and B.battles[0]["groups"].size() >= 4, "one battle of two fights (%d battles, %d groups)" % [B.battles.size(), B.battles[0]["groups"].size() if not B.battles.is_empty() else 0])
	var far := Vector2(700, 0)
	for k in 260:
		a2.pos = at + far + Vector2(0, 190)
		p2.pos = at + far + Vector2(20, 190)
		a1.pos = at
		p1.pos = at + Vector2(20, 0)
		a1.hp = a1.max_hp
		a2.hp = a2.max_hp
		p1.hp = p1.max_hp
		p2.hp = p2.max_hp
		sim.tick(0.05)
	check(B.battles.size() == 2, "drifted apart for split_secs, it splits in two (%d)" % B.battles.size())
	if B.battles.size() == 2: check(float(B.battles[0]["t0"]) == float(B.battles[1]["t0"]), "both parts keep the battle's start")

func test_battle_dynamics() -> void:
	print("\n== Battle dynamics: the charge and the set spear, the rear guard, the duel, the last stand ==")
	var sim = _new_sim()
	sim.scripted_ambush = false
	var B = sim.battle
	sim.predators.clear()
	var ids: Array = sim.rivals.clans.keys()
	var ca: Dictionary = sim.rivals.clans[ids[0]]
	var cb: Dictionary = sim.rivals.clans[ids[1]]
	B.wars = [["clan:" + ids[0], "clan:" + ids[1]]]
	var at: Vector2 = sim.living()[0].pos + Vector2(0, 300)
	var a = sim.rivals._spawn(ca, "warrior")
	var t = sim.rivals._spawn(cb, "warrior")
	for p in [a, t]:
		p.raid = true
		p.raid_t = 999.0
		p.weapon = "club"
	a.pos = at
	t.pos = at + Vector2(60, 0)
	sim.tick(0.05)
	check(B.has(a) and B.has(t), "two clans' warriors at war meet in a battle")
	var bt: Dictionary = B.battles[0]
	var fa: Dictionary = B.fighters[a.id]
	var ft: Dictionary = B.fighters[t.id]
	var ga: Dictionary = B._group(int(bt["id"]), int(fa["g"]))
	var gt: Dictionary = B._group(int(bt["id"]), int(ft["g"]))
	# a charge: the first blow of one running in, x charge.mult, rocks the foe
	a.pos = t.pos - Vector2(20, 0)
	gt["n"] = Vector2(-1, 0) # (t's group faces a)
	ga["cohesion"] = 1.0
	fa["tgt"] = t.id
	fa["place"] = B._arc(a.pos, t.pos)
	fa["run"] = true
	fa["melee"] = true
	a.cd = 0.0
	t.cd = 0.0
	var hp0: float = t.hp
	ft["sg"] = -1.0
	B._resolve_strikes()
	check(hp0 - t.hp > B.harm(a, t, 0.8) * 1.2, "a charge's first blow hits harder (%.1f)" % (hp0 - t.hp))
	check(t.cd >= float(B.C["charge"]["stagger_secs"]) - 1e-6, "and rocks the foe (%.2f)" % t.cd)
	# the set spear: a charge on a spear standing still in a line is turned round
	t.hp = t.max_hp
	a.hp = a.max_hp
	t.weapon = "spear"
	B.force = {"clan:" + ids[1]: "line"}
	gt["formation"] = "line"
	ft["still_at"] = t.pos
	ft["still_t"] = sim.time - 5.0
	fa["run"] = true
	fa["melee"] = true
	a.cd = 0.0
	var t_cd: float = 0.0
	t.cd = t_cd
	var a_hp: float = a.hp
	var t_hp: float = t.hp
	B._resolve_strikes()
	check(a.hp < a_hp and t.hp == t_hp, "against a set spear the charger is struck first and lands nothing")
	check(a.cd >= float(B.C["charge"]["stagger_secs"]) - 1e-6 and t.cd == t_cd, "the charger reels; the spear's own next blow keeps its time")
	# the rear guard: a side leaving in order leaves its hardiest behind, a group of its own
	for i in 4:
		var w = sim.rivals._spawn(ca, "warrior")
		w.raid = true
		w.raid_t = 999.0
		w.pos = a.pos + Vector2(0, 10 + i * 8)
		B._join(bt, w)
	var key_a: String = "clan:" + ids[0]
	check(B.order(int(bt["id"]), key_a, "leave"), "a side can be ordered to leave the field")
	var rears: Array = bt["groups"].filter(func(g): return g["side"] == key_a and g["tactic"] == "rear")
	check(rears.size() == 1 and rears[0]["members"].size() >= 2, "it leaves a rear guard behind (%d)" % (rears[0]["members"].size() if not rears.is_empty() else 0))
	check(bt["groups"].filter(func(g): return g["side"] == key_a and g["state"] == "withdrawing").size() >= 1, "the rest withdraw")
	if not rears.is_empty():
		rears[0]["rear_until"] = sim.time - 1.0
		B._group_state(bt, rears[0], 0.05)
		check(rears[0]["state"] == "withdrawing", "the rear guard follows when its time is up")
	# the duel: the winner's side takes heart, the loser's loses it
	B.wars = []
	for b in B.battles.duplicate(): B._end(b)
	B.wars = [["clan:" + ids[0], "clan:" + ids[1]]]
	sim.predators.clear()
	var d1 = sim.rivals._spawn(ca, "warrior")
	var d2 = sim.rivals._spawn(cb, "warrior")
	for p in [d1, d2]:
		p.raid = true
		p.raid_t = 999.0
	d1.pos = at
	d2.pos = at + Vector2(50, 0)
	sim.tick(0.05)
	var db: Dictionary = B.battles[0]
	db["duel"] = {"a": d1.id, "b": d2.id, "side_a": B.fighters[d1.id]["side"], "side_b": B.fighters[d2.id]["side"], "t0": sim.time}
	var g1: Dictionary = B._group(int(db["id"]), int(B.fighters[d1.id]["g"]))
	var g2: Dictionary = B._group(int(db["id"]), int(B.fighters[d2.id]["g"]))
	g1["morale"] = 0.5
	g2["morale"] = 0.5
	d2.hp = 0.0
	d2.dead = true
	B._duel_update(db)
	check(db["duel"].is_empty() and float(g1["morale"]) > 0.5 and float(g2["morale"]) < 0.5, "the duel's winner's side takes heart and the loser's loses it")
	# the last stand: alone among foes, one fights on and does not run
	B.wars = []
	for b in B.battles.duplicate(): B._end(b)
	B.wars = [["clan:" + ids[0], "clan:" + ids[1]]]
	sim.predators.clear()
	var lone = sim.rivals._spawn(ca, "warrior")
	lone.raid = true
	lone.raid_t = 999.0
	lone.pos = at
	var foes: Array = []
	for i in 3:
		var f = sim.rivals._spawn(cb, "warrior")
		f.raid = true
		f.raid_t = 999.0
		f.pos = at + Vector2.from_angle(float(i) * 2.1) * 30.0
		foes.append(f)
	sim.tick(0.05)
	var lb: Dictionary = B.battles[0]
	var lg: Dictionary = B._group(int(lb["id"]), int(B.fighters[lone.id]["g"]))
	B._nerve(lb, lg)
	check(B.fighters[lone.id].get("last", false), "alone among three foes, a last stand")
	lg["morale"] = 0.0
	B._group_state(lb, lg, 0.05)
	check(B.state_of(lone) == "in", "one making a last stand does not run when the group breaks")
	check(B.harm(lone, foes[0], 1.0) > B.harm(foes[0], lone, 1.0) * 1.2, "and strikes harder")
	B.wars = []

func test_battle_show() -> void:
	print("\n== What is shown of a battle and who may steer it: dials, chapters, the aftermath, orders ==")
	var sim = _new_sim()
	sim.scripted_ambush = false
	var B = sim.battle
	# the dials: clamped, only the three, presets
	var d: Dictionary = B.set_dials({"lethality": 9.0, "grit": 0.1, "pace": "fast", "speed": 3.0})
	check(d["lethality"] == 2.0 and d["grit"] == 0.5 and d["pace"] == 1.0 and not d.has("speed"), "dials are clamped and whitelisted (%s)" % [d])
	check(B.preset("brutal") and B.dial("lethality") > 1.0 and not B.preset("nonsense"), "presets set the dials; an unknown one is refused")
	B.preset("normal")
	sim.story.run([{"battle_dials": {"grit": 1.5}}], null)
	check(absf(B.dial("grit") - 1.5) < 1e-6, "a game master sets the dials through a story action")
	sim.story.run([{"battle_preset": "normal"}], null)
	var u = sim.living().filter(func(x): return x.role == "")[0]
	var c: Dictionary = sim.rivals.clans.values()[0]
	sim.predators.clear()
	var w = sim.rivals._spawn(c, "warrior")
	w.weapon = "club"
	w.pos = u.pos + Vector2(200, 0)
	var h1: float = B.harm(u, w, 1.0)
	B.set_dials({"lethality": 2.0})
	check(absf(B.harm(u, w, 1.0) - h1 * 2.0) < 1e-4, "lethality scales every blow")
	B.preset("normal")
	# the emergency bar's battle orders: refused with no battle of ours near
	sim.crisis.on = true
	check(B.ours_near(u.pos).is_empty() and not B.order_ours("hold", u.pos), "no battle of ours: no battle order")
	# a battle, its chapters and its aftermath
	w.pos = u.pos + Vector2(60, 0)
	w.raid = true
	w.raid_t = 999.0
	w.goal = u.pos
	sim.assign_attack(u, w)
	var told := {}
	sim.battle_ended.connect(func(r): told.merge(r))
	for i in 600:
		sim.tick(0.05)
		if not told.is_empty(): break
	check(not told.is_empty() and str(told.get("told", "")) != "", "the battle's aftermath is told (%s)" % str(told.get("told", "")).left(80))
	check(not told.get("chapters", []).is_empty(), "its chapters are recorded (%s)" % [told.get("chapters", [])])
	# a commit reaches only a reserve
	sim.predators.clear()
	var w2 = sim.rivals._spawn(c, "warrior")
	w2.pos = u.pos + Vector2(60, 0)
	w2.raid = true
	w2.raid_t = 999.0
	u.hp = u.max_hp
	sim.assign_attack(u, w2)
	sim.tick(0.05)
	check(not B.ours_near(u.pos).is_empty(), "a new battle of ours")
	check(not B.order_ours("commit", u.pos), "send the reserve: refused when there is none")
	var v = sim.living().filter(func(x): return x.role == "" and x != u)[0]
	v.pos = u.pos + Vector2(-200, 0)
	check(B.add_reserve(v), "a reserve joins the battle")
	check(B.order_ours("commit", u.pos), "send the reserve: it goes in")

func test_battle_dials() -> void:
	print("\n== The dials move the fight the way their names say (mirror fights) ==")
	var Bench = load("res://tools/battle_bench.gd")
	var base := {"mirror": true, "ours": 6, "theirs": 6, "their_leader": false}
	var dead := {}
	for lv in [0.5, 2.0]:
		var n := 0.0
		for sd in [11, 12, 13]:
			var o: Dictionary = base.duplicate()
			o["seed"] = sd
			o["dials"] = {"lethality": lv}
			var r: Dictionary = Bench.fight(o)
			n += float(r["ours_dead"] + r["theirs_dead"])
		dead[lv] = n
	check(float(dead[2.0]) > float(dead[0.5]), "more lethality, more dead (%.0f > %.0f)" % [dead[2.0], dead[0.5]])
	var secs := {}
	for pv in [0.5, 2.0]:
		var s := 0.0
		for sd in [11, 12, 13]:
			var o: Dictionary = base.duplicate()
			o["seed"] = sd
			o["dials"] = {"pace": pv}
			s += float(Bench.fight(o)["secs"])
		secs[pv] = s
	check(float(secs[2.0]) < float(secs[0.5]), "more pace, shorter fights (%.0f < %.0f s)" % [secs[2.0], secs[0.5]])

func test_battle_wounds_and_packs() -> void:
	print("\n== The wounded and the rescue; a wolf pack fought as a battle ==")
	var sim = _new_sim()
	sim.scripted_ambush = false
	var B = sim.battle
	check(not B.wounds_on, "the wounded are off unless a preset or a game master brings them in")
	check(B.preset("heroic") and B.wounds_on and B.preset("normal") and not B.wounds_on, "the heroic preset brings the wounded in; normal does not")
	B.set_wounds(true)
	sim.predators.clear()
	var ps: Array = sim.living().filter(func(x): return x.role == "")
	var u = ps[0]
	var friend = ps[1]
	var c: Dictionary = sim.rivals.clans.values()[0]
	var w = sim.rivals._spawn(c, "warrior")
	w.pos = u.pos + Vector2(40, 0)
	w.raid = true
	w.raid_t = 999.0
	w.goal = u.pos
	sim.assign_attack(u, w)
	sim.tick(0.05)
	check(B.has(u), "a battle")
	sim.hurt_unit(u, u.hp - 1.0, w)
	check(not u.dead and B.state_of(u) == "down", "brought low, they go down instead of dying")
	friend.pos = u.pos + Vector2(-60, 0)
	var bt: Dictionary = B.battles[0]
	B._join(bt, friend)
	w.pos = u.pos + Vector2(400, 0) # (the foe off: the friend is out of the press)
	var rescued := false
	for i in 400:
		sim.tick(0.05)
		w.pos = u.pos + Vector2(400, 0)
		if not B.has(u):
			rescued = true
			break
	check(rescued and not u.dead, "a friend carries them out of the fight, alive")
	# bleeding out: nobody to carry them
	sim.predators.clear()
	for b in B.battles.duplicate(): B._end(b)
	var v = ps[2]
	var w2 = sim.rivals._spawn(c, "warrior")
	w2.pos = v.pos + Vector2(40, 0)
	w2.raid = true
	w2.raid_t = 999.0
	sim.assign_attack(v, w2)
	sim.tick(0.05)
	sim.hurt_unit(v, v.hp - 1.0, w2)
	check(B.state_of(v) == "down", "down again")
	B.fighters[v.id]["bleed_until"] = sim.time - 1.0
	B._wounded(B.battles[0])
	check(v.dead, "left alone, they bleed out")
	B.set_wounds(false)
	# a wolf pack is a side; its biggest leads it; no duel, no tactics
	sim.predators.clear()
	for b in B.battles.duplicate(): B._end(b)
	var a = ps[3]
	var wolves: Array = []
	for i in 3:
		var wf = sim.spawn_predator(a.pos + Vector2(50 + i * 10, 0), a.pos)
		sim.hz.make_wolf(wf)
		wf.max_hp += float(i) # (the last is the biggest)
		wf.hp = wf.max_hp
		wolves.append(wf)
	sim.assign_attack(a, wolves[0])
	wolves[0].hit_t = sim.time
	sim.tick(0.05)
	check(B.has(wolves[0]) and B.coalition(wolves[0]) == "beasts:wolf", "a wolf fight is a battle, the pack a side of its own")
	check(B.hostile("beasts:wolf", "ours") and B.hostile("beasts:wolf", "clan:x"), "a pack goes for anyone")
	sim.tick(0.05)
	if not B.battles.is_empty():
		var sd: Dictionary = B.side_of(B.battles[0], "beasts:wolf")
		var big = wolves[2]
		check(not sd.is_empty() and (int(sd["commander"]) == big.id or not B.has(big)), "the biggest wolf leads the pack")
		check(B.battles[0].get("duel", {}).is_empty(), "no champions with beasts")
		var era0: int = sim.evo.era
		sim.evo.era = 3
		var og: Array = B.battles[0]["groups"].filter(func(g): return g["side"] == "ours")
		check(B._all_foes_are(B.battles[0], "ours", "beasts") and not B._all_foes_are(B.battles[0], "ours", "band"), "a fight with a pack is against beasts only")
		check(og.is_empty() or B._formation_for(B.battles[0], og[0]) == "swarm", "beasts are met as a crowd, not a line, whatever the age (formation_rules against)")
		sim.evo.era = era0

