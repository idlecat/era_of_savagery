## Metric runs (docs/make_it_fun.md G1): plays seeded games headless under scripted policies
## and reports whether the game's numbers land in their target bands, and whether they
## differ between policies (if hoarders and feasters fare the same, food decisions are theater).
##
## $GODOT --headless --path . --script res://tools/metrics.gd -- [--runs=4] [--days=12] [--seed=1]
##     [--policies=steward,hoarder,feaster] [--level=normal] [--map=the_ford|standard...] [--dt=0.1] [--out=/path.csv]
##     [--choose=autumn:2,festival:0] (these dilemmas take that option, whatever the policy says)
##     [--art-price=baseline|birth_projection|art_hands_control] (B2/D10, matched-seed experiment:
##       baseline gate; project birth food demand from baseline security; or count current art hands
##       in comfort coverage. Run all three with the same seeds and policies.)
##     [--winter=white|wolf|lean|mild] (the first winter is that kind: hz.set_winter, as a game master would)
##     [--cap=N] [--decay=N] (G3: the director's tension cap / decay for this run's level, on a copy
##     of director.json: nothing on disk changes)
##     [--baseline=res://tests/balance_baseline.json [--write-baseline]] (G2, the balance canary: compare each
##     policy's summary with the baseline and warn where a metric moved past its tolerance, or write it anew)
##     [--lands=steppe,woodland] (on a random --map: every policy and seed is played on each of these
##     lands, a group of its own in the divergence report)
##     [--emergence] (VISION.md §4, vision_plan phase 5: divergence, stylized facts, M2
##     population/coverage/household measures, M3 raid pressure, M6 cadence/naturalness and
##     time-to-town, plus the seeded M1 160-person village; CI findings are warnings only)
##     The adaptation report (always): repeat kills by the same beast, news's time to common talk,
##     news forgotten before it, hunts and beasts slain after one, against ADAPT_BANDS.
##     [--jobs=N] (games played at once, each in its own Godot process; default: the machine's cores.
##     Every game starts from its own seed in a fresh process, so the numbers don't depend on N;
##     --jobs=1 plays them one after another in this process)
##
## A policy is a game-master script, tests/policies/<id>.json, using only the operations a
## game master has (so the harness is also a smoke test of that surface):
##   steward     appoint a Steward (the best at lore) first
##   dilemmas    "first" | "last": which enabled option of a posed dilemma it takes
##               (routine matters the Steward decides itself)
##   emergency   "first" | "last": which allowed effect it gives an interrupted contract
##   contracts   {every_days, kinds: [settle|research|seek|war], directive}: seals one with
##               contracts.seal() (the offline persona plans it) when none is running
##   rules       [{when: conditions (story.holds), every_days (default 1), once,
##                 do: story actions, order: structure (improve.order), set: {policy: choice}}]
## Forecast calibration (A0): contracts.forecast() read at sealing (c.forecast) against the
## first abort reason each contract actually met.
extends SceneTree

const Sim = preload("res://scripts/sim.gd")
const D = preload("res://scripts/data.gd")
const MapGen = preload("res://scripts/mapgen.gd")
const Scenarios = preload("res://scripts/scenarios.gd")
const Cultures = preload("res://scripts/cultures.gd")
const Parallel = preload("res://tools/parallel.gd")

## The target bands: [low, high] share of runs (or a value), docs/make_it_fun.md G1.
const BANDS := {"near_miss": [0.6, 0.9], "famine": [0.1, 0.25]}
## A close call (near_miss, and famine's sickness in a hungry camp): the stores under this many
## days of the tribe's eating (society.gd food_demand), whatever the granaries could hold.
const SHORT_DAYS := 0.5
## Share of outposts (settle contracts that ended) interrupted at least once: most should
## be quiet enough that an interrupt is news, some must be hit (make_it_fun G1).
const OUTPOST_BAND := [0.4, 0.7]
## Naturalness (VISION.md §4): do people act like people? Sampled once a game second over
## the grown-ups. Bands are [low, high]; a value outside is a finding to look at by watching.
##   walk       share of working time (a work job) spent walking
##   empty      share of working time spent walking with empty hands
##   switches   changes from one kind of work straight to another, per person-hour of work
##   stuck      times someone with work stood still, hands idle, for STUCK_SECS, per person-day
##   night_up   share of the night grown-ups at home spend awake with nothing to do
##   left_kills kills left with meat on them, nobody at them for a day, per run
const NATURAL_BANDS := {"walk": [0.15, 0.6], "empty": [0.0, 0.4], "switches": [0.0, 1.5], "stuck": [0.0, 0.5], "night_up": [0.0, 0.1], "left_kills": [0.0, 0.5]}
const WORK_JOBS := ["gather", "build", "tend", "art", "ritual", "experiment", "seek", "trade_trip"]
const STUCK_SECS := 15.0
var SOCIETY: Dictionary = preload("res://scripts/config.gd").load_cfg("society")

var a := {}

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

func _initialize() -> void:
	for s in OS.get_cmdline_user_args():
		var kv := s.trim_prefix("--").split("=", true, 1)
		a[kv[0]] = kv[1] if kv.size() > 1 else "1"
	var art_price_mode := str(a.get("art-price", "baseline"))
	if not art_price_mode in ["baseline", "birth_projection", "art_hands_control"]:
		push_error("metrics: --art-price must be baseline, birth_projection or art_hands_control")
		_end(1)
		return
	var runs := int(a.get("runs", "4"))
	var seed0 := int(a.get("seed", "1"))
	var pols: Array = str(a.get("policies", "steward,hoarder,feaster")).split(",", false)
	var games: Array = [] # [policy id, seed, land], in the report's order
	var lands: Array = str(a.get("lands", a.get("land", "random"))).split(",", false)
	for pid in pols:
		if _load_policy(pid).is_empty():
			push_error("no policy tests/policies/%s.json" % pid)
			continue
		for ld in lands:
			for i in runs: games.append([pid, seed0 + i, ld])
	var order_games: Array = []
	var m6_games: Array = []
	if a.has("emergence"):
		for i in runs:
			order_games.append(["steward", seed0 + i, "the_ford"])
			m6_games.append(["steward", seed0 + i, "the_ford"])
	if a.has("worker"):
		_work(games)
		return
	var t0 := Time.get_ticks_msec()
	var jobs := mini(int(a.get("jobs", str(Parallel.default_jobs()))), games.size())
	var rows: Array = _play_parallel(games, jobs) if jobs > 1 else _play_here(games)
	var order_rows: Array = []
	for g in order_games:
		var r := _play(_load_policy(g[0]), g[1], g[2], true, "the_ford")
		order_rows.append(r)
		var large_order: Array = r["daily"].filter(func(x): return int(x["pop"]) >= 150 and float(x["share"]["order"]) >= 0.0).map(func(x): return float(x["share"]["order"]))
		print("  M1 seed %d order-village: started %d, ended %d people; order share %.2f" % [g[1], r["m1_start_pop"], r["alive"], _avg(large_order)])
	var m6_rows: Array = []
	for g in m6_games: m6_rows.append(_play(_load_policy(g[0]), g[1], g[2], false, "the_ford", true))
	_report(rows, pols, order_rows, m6_rows)
	var output_rows: Array = rows.duplicate()
	output_rows.append_array(order_rows)
	output_rows.append_array(m6_rows)
	if a.has("out"):
		var keys: Array = output_rows[0].keys().filter(func(k): return not k in ["forecasts", "causes", "challenges", "society", "daily", "structure"]) if not output_rows.is_empty() else []
		var csv := ",".join(keys) + "\n"
		for r in output_rows: csv += ",".join(keys.map(func(k): return str(r[k]).replace(",", ";"))) + "\n"
		var f := FileAccess.open(a["out"], FileAccess.WRITE)
		f.store_string(csv)
		f.close()
	print("metrics: %d runs in %.0fs%s" % [output_rows.size(), (Time.get_ticks_msec() - t0) / 1000.0, (", %d at a time" % jobs) if jobs > 1 else ""])
	_end()

## Plays the games one after another in this process.
func _play_here(games: Array) -> Array:
	var rows: Array = []
	for g in games:
		var r := _play(_load_policy(g[0]), g[1], g[2])
		rows.append(r)
		print("  %s seed %d %s: %s" % [g[0], g[1], g[2], _short(r)])
	return rows

## A worker (--worker=<file> --game=<index>): plays one game of the list and writes its row there.
func _work(games: Array) -> void:
	var i := int(a.get("game", "-1"))
	if i < 0 or i >= games.size():
		push_error("metrics worker: no game %d" % i)
		_end(1)
		return
	var r := _play(_load_policy(games[i][0]), games[i][1], games[i][2])
	var f := FileAccess.open(a["worker"], FileAccess.WRITE)
	f.store_var(r) # (binary: keeps the dictionaries' key order and the numbers' types, which the report reads)
	f.close()
	_end()

## Plays the games `jobs` at a time, each in its own headless Godot running this script as a
## worker (tools/parallel.gd), and returns their rows in the games' order. A worker's output
## is shown only where it says more than the engine's notes at exit; a game whose worker
## fails is left out.
func _play_parallel(games: Array, jobs: int) -> Array:
	var dir := OS.get_user_data_dir().path_join("metrics_jobs/%d" % OS.get_process_id())
	DirAccess.make_dir_recursive_absolute(dir)
	var pass_on: Array = Array(OS.get_cmdline_user_args()).filter(func(s): return not (s.begins_with("--jobs") or s.begins_with("--out") or s.begins_with("--baseline") or s.begins_with("--write-baseline")))
	var files: Array = []
	var arg_lists: Array = []
	for i in games.size():
		files.append(dir.path_join("game_%d.bin" % i))
		arg_lists.append(pass_on + ["--worker=" + files[i], "--game=%d" % i])
	var rows: Array = []
	rows.resize(games.size())
	Parallel.run("res://tools/metrics.gd", arg_lists, jobs, func(i: int, _ok: bool, text: String):
		if text.strip_edges() != "": printerr("--- %s seed %d %s says:\n%s" % [games[i][0], games[i][1], games[i][2], text.strip_edges()])
		var f := FileAccess.open(files[i], FileAccess.READ)
		if f:
			rows[i] = f.get_var()
			f.close()
			DirAccess.remove_absolute(files[i])
		if rows[i] is Dictionary: print("  %s seed %d %s: %s" % [games[i][0], games[i][1], games[i][2], _short(rows[i])])
		else: push_error("metrics: %s seed %d (%s) gave no result (its worker failed)" % games[i]))
	DirAccess.remove_absolute(dir)
	return rows.filter(func(r): return r is Dictionary)

func _load_policy(id: String) -> Dictionary:
	var path := "res://tests/policies/%s.json" % id
	if not FileAccess.file_exists(path): return {}
	var p = JSON.parse_string(FileAccess.get_file_as_string(path))
	return p if p is Dictionary else {}

## Seeded measurement cohorts: enough longhouses for the target population and a cohort-sized
## food store for the window. M1 uses 160 and disables institutional order; M6 uses 320 with
## the configured society rules and measures naturalness with household systems active.
func _seed_order_village(sim, days: int) -> int:
	return _seed_cohort(sim, days, 160)

func _seed_m6_cohort(sim, days: int) -> int:
	return _seed_cohort(sim, days, 320)

func _seed_cohort(sim, days: int, target: int) -> int:
	var missing := maxi(0, target - sim.pop_cap())
	var house_cap := int(D.STRUCTURES["longhouse"].get("cap", 8))
	var houses := ceili(float(missing) / maxf(1.0, float(house_cap)))
	for i in houses:
		var at := D.VILLAGE + Vector2.from_angle(TAU * float(i) / maxf(1.0, float(houses))) * 260.0
		sim.add_structure("longhouse", at, true)
	sim.buildings_changed()
	sim.homes_changed()
	var batch := int(sim.RULES["migration"]["most_at_once"])
	while sim.living().size() < target:
		var need: int = target - sim.living().size()
		var joined: Array = sim.folk.add_family(mini(need, batch))
		if joined.is_empty(): break
	sim.fam.ensure()
	var reserve := float(target) * 4.0 * float(days + 5)
	sim.FOOD_STORE_BASE = ceili(reserve) # cohort-sized store: no rot above capacity during the short measurement
	sim.give({"food": reserve})
	sim.soc.public_purse = sim.soc.cost_value(sim.stock)
	sim.improve.on = false # keep cohort housing fixed during the short measurement window
	return sim.living().size()

# ------------------------------------------------------------ one game
func _play(pol: Dictionary, sd: int, land := "random", order_case := false, map_override := "", m6_case := false) -> Dictionary:
	var run_days := int(a.get("days", "12"))
	if order_case or m6_case: run_days = mini(run_days, FACT_MIN + 1) # six-day measurement windows
	var m: String = map_override if map_override != "" else a.get("map", "the_ford")
	Cultures.apply(a.get("culture", ""))
	if MapGen.SIZES.has(m): MapGen.generate(m, int(a.get("tribes", "3")), sd, land)
	else: Scenarios.apply(m)
	seed(sd)
	var sim = Sim.new()
	sim.hz.level = a.get("level", "normal")
	if a.has("cap") or a.has("decay"): # (G3: try the director's numbers without touching the config)
		var dc: Dictionary = sim.director.C.duplicate(true)
		var lv: Dictionary = dc["levels"][sim.hz.level]
		if a.has("cap"): lv["cap"] = float(a["cap"])
		if a.has("decay"): lv["decay"] = float(a["decay"])
		sim.director.C = dc
	var art_price_mode := str(a.get("art-price", "baseline"))
	var society_cfg: Dictionary = sim.soc.S.duplicate(true)
	society_cfg["work"]["birth_projection"] = art_price_mode == "birth_projection"
	society_cfg["work"]["art_hand_control"] = art_price_mode == "art_hands_control"
	if order_case: society_cfg["order"]["institutions"] = [] # (M1: calculator's --no-institutions condition)
	sim.soc.S = society_cfg
	sim.new_game()
	var m1_start_pop := _seed_order_village(sim, run_days) if order_case else 0
	var m6_start_pop := _seed_m6_cohort(sim, run_days) if m6_case else 0
	if a.get("storyteller", "on") == "off": sim.set_storyteller(false) # (the society alone, vision_plan 0.5)
	if pol.get("steward", true):
		var best = null
		for u in sim.living():
			if u.role == "" and (best == null or u.lv("lore") > best.lv("lore")): best = u
		if best: sim.appoint(best, "steward")
	var initial_born := {}
	for u in sim.units:
		if u.born_t > -1000.0: initial_born[u.id] = true
	var r := {"policy": pol["id"], "art_price_mode": art_price_mode, "m1_order_case": order_case, "m1_start_pop": m1_start_pop, "m6_case": m6_case, "m6_start_pop": m6_start_pop, "seed": sd, "land": land if MapGen.SIZES.has(m) else m, "days": 0, "alive": 0, "deaths": 0, "deaths_d20": 0, "starved": 0, "killed": 0, "killed_by": "", "other_deaths": 0, "left": 0,
		"near_miss": false, "sick_wave": false, "hungry_sick": false, "famine": false, "hungry_hours": 0.0, "min_food_frac": 1.0, "births": 0, "children_end": 0, "food_end": 0.0,
		"dilemmas": 0, "dilemma_fired": {}, "feats": 0, "interrupts": 0, "crises": 0, "sealed": 0, "seal_refused": 0,
		"pauses_per_hour": 0.0, "max_gap_days": 0.0, "era2_day": -1, "ranks": 0, "first_rank_day": -1, "craft_gate_day": -1, "causes": [],
		"winter_kind": "", "autumn_pick": "", "winter_deaths": 0, "winter_min_food": 1.0, "winter_hungry_h": 0.0,
		"winter_mood": 0.0, "winter_n": 0, "winter_packs": 0, "winter_blizzards": 0, "winter_held": 0, "winter_cold_hp": 0.0, "winter_bitten": 0, "mood_end": 0.0}
	var meaningful: Array = [0.0] # game times of meaningful events
	sim.feat_added.connect(func(_f): r["feats"] += 1; meaningful.append(sim.time))
	sim.event_fired.connect(func(id):
		if a.has("emergence"):
			var counts: Dictionary = r["dilemma_fired"]
			counts[str(id)] = int(counts.get(str(id), 0)) + 1
	)
	var first_abort := {}
	var raid_probe := {"plans": 0, "candidates": 0, "profitable": 0, "deterred": 0, "band_size_sum": 0.0, "net_sum": 0.0, "launched": 0, "success_days": {}, "successful": 0, "torch_days": {}, "torched": 0, "food": 0.0}
	sim.rivals.raid_plan_evaluated.connect(func(_id, candidates, best):
		raid_probe["plans"] += 1
		for option in candidates:
			raid_probe["candidates"] += 1
			raid_probe["band_size_sum"] += float(option["band"])
			raid_probe["net_sum"] += float(option["net"])
		if not candidates.is_empty():
			if float(best["net"]) > 0.0: raid_probe["profitable"] += 1
			else: raid_probe["deterred"] += 1
	)
	sim.rivals.raid_launched.connect(func(_id, _size): raid_probe["launched"] += 1)
	sim.rivals.raid_succeeded.connect(func(id, amount, torched):
		var key := "%s:%d" % [id, sim.day()]
		if not raid_probe["success_days"].has(key):
			raid_probe["success_days"][key] = true
			raid_probe["successful"] += 1
		if torched and not raid_probe["torch_days"].has(key):
			raid_probe["torch_days"][key] = true
			raid_probe["torched"] += 1
		raid_probe["food"] += amount
	)
	sim.contract_interrupted.connect(func(c):
		r["interrupts"] += 1
		meaningful.append(sim.time)
		if not first_abort.has(c.id): first_abort[c.id] = c.abort_reason
		r["causes"].append(_cause(sim, c)))
	sim.crisis_started.connect(func(_c): r["crises"] += 1; meaningful.append(sim.time))
	var days: int = run_days
	var dt := float(a.get("dt", "0.1"))
	var end_t := days * D.DAY_LEN
	var last_pending := ""
	var next_sample := 0.0
	var last_day := -1
	var rule_t := {}
	var last_seal := -1e9
	var dead_seen := {}
	var nat := {"work": 0.0, "walk": 0.0, "empty": 0.0, "switches": 0, "stuck": 0, "night": 0.0, "night_up": 0.0, "person_days": 0.0, "u": {}, "kills": {}}
	var soc := {"state": {}, "cols": {}, "src": {}, "pos": {}, "adult_s": 0.0, "pop_s": 0.0, "n": 0}
	var daily: Array = [] # one sample a day: the emergence reports' series (_day_sample)
	while sim.time < end_t and not sim.living().is_empty():
		# the player's seat, played by the policy
		if sim.pending_event != "":
			if sim.pending_event != last_pending:
				r["dilemmas"] += 1
				meaningful.append(sim.time)
			last_pending = sim.pending_event
			var pick := _pick(sim, sim.pending_event, str(pol.get("dilemmas", "first")))
			if sim.pending_event == "autumn" and r["autumn_pick"] == "": r["autumn_pick"] = str(sim.event_def("autumn")["options"][pick]["label"])
			if sim.pending_event == "autumn" and a.has("winter"): sim.hz.set_winter(str(a["winter"]))
			sim.resolve_event(sim.pending_event, pick)
		else: last_pending = ""
		for c in sim.contracts.list:
			if c.status == "interrupted":
				var eff: Array = sim.contracts.allowed_effects(c)
				sim.contracts.resolve(c, eff[0] if pol.get("emergency", "first") == "first" else eff[-1])
		if not sim.improve.asking.is_empty(): sim.improve.choose(sim.improve.asking["options"][0], "")
		if sim.day() != last_day:
			last_day = sim.day()
			_day_sample(sim, soc, daily, nat, raid_probe)
			_rules(sim, pol, rule_t)
			var cp: Dictionary = pol.get("contracts", {})
			if not cp.is_empty() and sim.time - last_seal >= float(cp.get("every_days", 3)) * D.DAY_LEN and not sim.contracts.list.any(func(c): return sim.contracts.is_running(c)):
				last_seal = sim.time
				var ok := _seal(sim, cp)
				if ok: r["sealed"] += 1
				else: r["seal_refused"] += 1
		sim.paused = false
		sim.tick(dt)
		if sim.time >= next_sample:
			next_sample = sim.time + 1.0
			_sample(sim, r, dead_seen)
			_natural(sim, nat)
			_society(sim, soc)
	r["days"] = snappedf(sim.time / D.DAY_LEN, 0.1)
	r["alive"] = sim.living().size()
	r["births"] = sim.units.filter(func(u): return u.born_t > -1000.0 and not initial_born.has(u.id)).size()
	r["children_end"] = sim.living().filter(func(u): return u.role == "child").size()
	r["food_end"] = float(sim.stock["food"])
	r["famine"] = r["starved"] > 0 or r["hungry_sick"] or r["left"] > 0 # (a sickness wave counts when it strikes a hungry camp)
	r["hungry_hours"] = snappedf(r["hungry_hours"], 0.1)
	var hours := maxf(1.0, sim.time / (D.DAY_LEN / 24.0))
	r["pauses_per_hour"] = snappedf(float(r["dilemmas"] + r["feats"] + r["interrupts"] + r["crises"]) / hours, 0.01)
	meaningful.append(sim.time)
	meaningful.sort()
	for i in range(1, meaningful.size()): r["max_gap_days"] = maxf(r["max_gap_days"], snappedf((meaningful[i] - meaningful[i - 1]) / D.DAY_LEN, 0.1))
	r["min_food_frac"] = snappedf(r["min_food_frac"], 0.01)
	r["mood_end"] = roundi(sim.folk.mood)
	var nem: String = sim.rivals.nemesis_id()
	r["nemesis"] = nem
	r["challenges"] = sim.challenges.done.duplicate()
	r["feud_over"] = nem != "" and sim.rivals.clans[nem].get("feud_over", false)
	r["nemesis_raids"] = 0
	r["other_raids"] = 0
	r["successions"] = 0
	for id in sim.rivals.clans:
		var cl: Dictionary = sim.rivals.clans[id]
		var n: int = cl.get("ledger", []).filter(func(e): return e["kind"] == "raided").size()
		if id == nem: r["nemesis_raids"] += n
		else: r["other_raids"] += n
		if float(cl.get("chief_t", 0.0)) > 0.0: r["successions"] += 1
	r["winter_mood"] = roundi(r["winter_mood"] / maxf(1, r["winter_n"]))
	r["winter_cold_hp"] = roundi(r["winter_cold_hp"])
	for k in r.keys():
		if str(k).begins_with("_"): r.erase(k)
	var fcs: Array = []
	for c in sim.contracts.list:
		if c.forecast.is_empty() or (sim.contracts.is_running(c) and not first_abort.has(c.id)): continue # (still under way, no verdict yet)
		var scores := {}
		for x in c.forecast["reasons"]: scores[x["id"]] = x["score"]
		var first: String = first_abort.get(c.id, "")
		fcs.append({"events": c.said.keys().filter(func(k): return str(k).begins_with("ev_") and k != "ev_t").size(), "secs": float(c.said.get("clock", 0.0)), "kind": c.kind, "risk": c.forecast["risk"], "top": c.forecast["reasons"][0]["id"] if not c.forecast["reasons"].is_empty() else "",
			"first": first, "named": first != "" and sim.contracts.foresaw(c, first), "scores": scores})
	r["forecasts"] = fcs
	var left := 0
	for id in nat["kills"]:
		var n = sim.node_by_id(id)
		if n and n.kind == "carcass" and n.amount >= 1 and sim.time - float(nat["kills"][id]) > D.DAY_LEN: left += 1
	var wh := maxf(1.0, nat["work"]) # person-seconds of work
	r["natural"] = {"walk": nat["walk"] / wh, "empty": nat["empty"] / wh, "switches": nat["switches"] / maxf(0.01, nat["work"] / (D.DAY_LEN / 24.0)),
		"stuck": nat["stuck"] / maxf(0.01, nat["person_days"]), "night_up": nat["night_up"] / maxf(1.0, nat["night"]), "left_kills": float(left)}
	soc["ledger"] = sim.food_summary()
	soc["wealth"] = {"wealth": sim.soc.wealth(), "output": sim.soc.output_per_head(), "standard": sim.soc.standard()}
	soc["tools"] = {"stock": float(sim.stock.get("tools", 0.0)), "cov": sim.soc.coverage_of("tools") if sim.soc.can_make("tools") else -1.0,
		"mult": sim.soc.tool_mult("food"), "makers": sim.living().filter(func(u): return u.career == "toolmaker").size()}
	r["society"] = soc
	r["families"] = _families(sim)
	var dg: Dictionary = sim.danger.summary()
	var sp: Dictionary = sim.gossip.spread_stats("danger") # (danger's news: fame is meant to be forgotten)
	r["adapt"] = {"beast_kills": dg["beast_kills"], "repeat_kills": dg["repeat_kills"], "hunts": dg["hunts_called"], "hunted_slain": dg["hunted_slain"],
		"habits": dg["habits"], "wariness": dg["wariness"],
		"news_secs": sim.gossip.spread_log.filter(func(h): return h["kind"] == "danger" and float(h["secs"]) >= 0.0).map(func(h): return float(h["secs"])), "news_n": int(sp["n"])}
	_day_sample(sim, soc, daily, nat, raid_probe)
	r["m3_plan_evaluations"] = raid_probe["plans"]
	r["m3_candidate_bands"] = raid_probe["candidates"]
	r["m3_profitable_plans"] = raid_probe["profitable"]
	r["m3_deterred_plans"] = raid_probe["deterred"]
	r["m3_mean_band_size"] = raid_probe["band_size_sum"] / maxf(1.0, float(raid_probe["candidates"]))
	r["m3_mean_candidate_net"] = raid_probe["net_sum"] / maxf(1.0, float(raid_probe["candidates"]))
	r["m3_launched"] = raid_probe["launched"]
	r["m3_successful_raids"] = raid_probe["successful"]
	r["m3_torched_raid_days"] = raid_probe["torched"]
	r["m3_food_stolen"] = raid_probe["food"]
	r["daily"] = daily
	r["m6_population_min"] = daily.map(func(x): return int(x["pop"])).min() if m6_case and not daily.is_empty() else 0
	r["town_day"] = _first_level_day(daily, "town")
	r["city_day"] = _first_level_day(daily, "city")
	var m2 := _m2_measures(daily)
	r.merge(m2, true)
	r["city_lacks"] = sim.tier_lacks(D.VILLAGE, sim.tier_row("city")) # home-settlement gates; food stores are tribe-wide
	r["structure"] = _structure(sim, daily, r)
	r["min_food_days"] = snappedf(float(r.get("min_food_days", 99.0)), 0.01)
	r["short_hours"] = snappedf(float(r.get("short_hours", 0.0)), 0.1)
	sim.dispose()
	return r

func _sample(sim, r: Dictionary, dead_seen: Dictionary) -> void:
	var frac: float = sim.stock["food"] / maxf(1.0, float(sim.food_cap()))
	if sim.hz.winter() and sim.hz.year() == 1:
		r["winter_kind"] = sim.hz.winter_kind
		r["winter_mood"] += sim.folk.mood
		r["winter_n"] += 1
		for p in sim.predators:
			if p.kind == "wolf" and not r.has("_w%d" % p.id): # (a new wolf: count packs by their first member)
				r["_w%d" % p.id] = true
				if not r.has("_pack%d" % int(sim.time / 20.0)): r["winter_packs"] += 1
				r["_pack%d" % int(sim.time / 20.0)] = true
		if sim.hz.weather == "blizzard" and not r.get("_bz", false): r["winter_blizzards"] += 1
		r["_bz"] = sim.hz.weather == "blizzard"
		r["winter_held"] = sim.director.held.filter(func(h): return sim.hz.season_idx() == 3 and sim.time - h["t"] < D.DAY_LEN * sim.hz.SEASON_DAYS).size()
		for u in sim.living():
			r["winter_cold_hp"] += sim.hz.cold_rate(u, sim.near_warmth(u))
			if u.last_hit_t > sim.time - 1.0: r["winter_bitten"] += 1
		r["winter_min_food"] = minf(r["winter_min_food"], frac)
		if frac < 0.02: r["winter_hungry_h"] += 1.0 / (D.DAY_LEN / 24.0)
		for u in sim.units:
			if u.dead and not u.gone and not dead_seen.has(u.id): r["winter_deaths"] += 1
	if sim.day() > 1: r["min_food_frac"] = minf(r["min_food_frac"], frac)
	var eat_day: float = sim.soc.food_demand(sim.hz.season_idx()) # (food in days of eating: what "close to starving" means, whatever the granaries hold)
	var fdays: float = sim.stock["food"] / maxf(1.0, eat_day)
	if fdays < SHORT_DAYS and sim.day() > 1: r["near_miss"] = true # (G1: a close call is the stores under SHORT_DAYS of eating; it was 15% of the granaries, which since they hold a winter read a camp with days of food as one)
	if sim.day() > 1:
		r["min_food_days"] = minf(float(r.get("min_food_days", 99.0)), fdays)
		if fdays < SHORT_DAYS: r["short_hours"] = float(r.get("short_hours", 0.0)) + 1.0 / (D.DAY_LEN / 24.0)
	if frac < 0.02 and sim.day() > 1: r["hungry_hours"] += 1.0 / (D.DAY_LEN / 24.0) # (game hours with empty stores)
	if sim.living().filter(func(u): return u.sick > 0).size() >= 3:
		r["sick_wave"] = true
		if fdays < SHORT_DAYS: r["hungry_sick"] = true # (a sickness wave in a camp short of food)
	for u in sim.units:
		if not u.dead or dead_seen.has(u.id): continue
		dead_seen[u.id] = true
		if u.gone:
			r["left"] += 1
			continue
		r["deaths"] += 1
		if sim.day() <= 20: r["deaths_d20"] += 1
		if u.hunger <= 1.0 and u.death_cause == sim.tr("lost to hunger and cold"): r["starved"] += 1
		elif u.death_cause.begins_with(sim.tr("slain by a %s").split("%")[0]):
			r["killed"] += 1
			r["killed_by"] = String(r["killed_by"]) + ("," if String(r["killed_by"]) != "" else "") + u.death_cause.substr(sim.tr("slain by a %s").split("%")[0].length()) # (what killed them, for the line of each game)
		else:
			r["other_deaths"] += 1
			r["other_by"] = String(r.get("other_by", "")) + ("," if String(r.get("other_by", "")) != "" else "") + u.death_cause
	if r["era2_day"] < 0 and sim.evo.era >= 2: r["era2_day"] = sim.day()
	var held := 0
	for u in sim.living():
		for k in D.SKILLS:
			if sim.ranks.rank(u, k) != "": held += 1
	r["ranks"] = held
	if held > 0 and r["first_rank_day"] < 0: r["first_rank_day"] = sim.day()
	if r["craft_gate_day"] < 0 and sim.ranks.tribe_has("fine_craft"): r["craft_gate_day"] = sim.day()

## What interrupted a contract, for the report: its kind, the abort reason and, for an
## attack, what was there (the nearest attacker's kind within the abort radius, or "hit").
func _cause(sim, c) -> String:
	var what := ""
	if c.abort_reason == "enemy_attack":
		var near: Array = sim.active_predators_near(c.site, 260)
		near.sort_custom(func(x, y): return x.pos.distance_to(c.site) < y.pos.distance_to(c.site))
		what = (near[0].kind + (":guard" if near[0].guard else "")) if not near.is_empty() else "hit away from the site"
	elif c.abort_reason == "natural_disaster": what = str(sim.flags.get("disaster", "flood")) if sim.flags.get("disaster_t", -1.0) >= sim.flags.get("flood_active", -1.0) else "flood"
	return "%s %s %s (%d%%, n%d)" % [c.kind, c.abort_reason, what, roundi(c.progress * 100), c.interruptions]

## The option a policy takes: the first or last one that can be chosen (or the one
## --choose names for this dilemma, if it can be chosen).
func _first_level_day(daily: Array, level: String) -> int:
	for x in daily:
		if str(x["level"]) == level: return int(x["day"])
	return -1

func _day_label(day: int) -> String:
	return "not reached" if day < 0 else "day %d" % day

func _pick(sim, id: String, how: String) -> int:
	var opts: Array = sim.event_def(id).get("options", [])
	for kv in str(a.get("choose", "")).split(",", false):
		var p: PackedStringArray = kv.split(":")
		if p.size() == 2 and p[0] == id and int(p[1]) < opts.size() and opts[int(p[1])].get("enabled", true): return int(p[1])
	return sim.auto.pick_from(opts, how) # (the automated mode's own answer: autopilot.gd; the dilemma read once)

## The policy's rules and contracts: the automated mode's (autopilot.gd), so a policy plays
## the same here as in the game.
func _rules(sim, pol: Dictionary, rule_t: Dictionary) -> void: sim.auto.run_rules(pol, rule_t)

func _seal(sim, cp: Dictionary) -> bool: return sim.auto.seal_one(cp)

# ------------------------------------------------------------ report
func _short(r: Dictionary) -> String:
	return "alive %d, deaths %d (starved %d, killed %d%s, other %d%s, left %d), empty stores %.0fh, sick wave %s, min food %d%%, near-miss %s, famine %s, sealed %d, interrupts %d, %.2f pauses/h, max gap %.1fd, era2 d%d, ranks %d (craft gate d%d), town %s, city %s" % [
		r["alive"], r["deaths"], r["starved"], r["killed"], (" by " + String(r.get("killed_by", ""))) if String(r.get("killed_by", "")) != "" else "", r["other_deaths"], (": " + String(r.get("other_by", ""))) if String(r.get("other_by", "")) != "" else "", r["left"], r["hungry_hours"], r["sick_wave"], roundi(r["min_food_frac"] * 100), r["near_miss"], r["famine"], r["sealed"], r["interrupts"], r["pauses_per_hour"], r["max_gap_days"], r["era2_day"], r["ranks"], r["craft_gate_day"], _day_label(int(r["town_day"])), _day_label(int(r["city_day"]))]

func _report(rows: Array, pols: Array, order_rows: Array = [], m6_rows: Array = []) -> void:
	print("\n== G1 metrics (%s days, %s, %s, art-price: %s%s) ==" % [a.get("days", "12"), a.get("map", "the_ford"), a.get("level", "normal"), a.get("art-price", "baseline"), (", director cap %s decay %s" % [a.get("cap", "-"), a.get("decay", "-")]) if a.has("cap") or a.has("decay") else ""])
	print("policy    runs  near-miss  famine  deaths  starved  killed  left  empty-h  min-food  sealed  intr  pause/h  max-gap  era2  ranks  craft-gate")
	var summ := {}
	for pid in pols:
		var rs: Array = rows.filter(func(r): return r["policy"] == pid)
		if rs.is_empty(): continue
		var n := float(rs.size())
		var s := {
			"near_miss": rs.filter(func(r): return r["near_miss"]).size() / n,
			"famine": rs.filter(func(r): return r["famine"]).size() / n,
			"deaths": _mean(rs, "deaths"), "starved": _mean(rs, "starved"), "killed": _mean(rs, "killed"), "left": _mean(rs, "left"), "empty": _mean(rs, "hungry_hours"),
			"min_food": _mean(rs, "min_food_frac"), "sealed": _mean(rs, "sealed"), "interrupts": _mean(rs, "interrupts"),
			"pauses": _mean(rs, "pauses_per_hour"), "gap": _mean(rs, "max_gap_days"),
			"era2": rs.filter(func(r): return r["era2_day"] >= 0).size() / n,
			"ranks": _mean(rs, "ranks"), "craft_gate": rs.filter(func(r): return r["craft_gate_day"] >= 0).size() / n}
		summ[pid] = s
		print("%-9s %4d  %8d%%  %5d%%  %6.1f  %7.1f  %6.1f  %4.1f  %7.0f  %7d%%  %6.1f  %4.1f  %7.2f  %6.1fd  %3d%%  %5.1f  %9d%%" % [pid, rs.size(), roundi(s["near_miss"] * 100), roundi(s["famine"] * 100), s["deaths"], s["starved"], s["killed"], s["left"], s["empty"], roundi(s["min_food"] * 100), s["sealed"], s["interrupts"], s["pauses"], s["gap"], roundi(s["era2"] * 100), s["ranks"], roundi(s["craft_gate"] * 100)])
	print("\nBands (share of runs): near-miss %d-%d%%, famine consequences %d-%d%%." % [BANDS["near_miss"][0] * 100, BANDS["near_miss"][1] * 100, BANDS["famine"][0] * 100, BANDS["famine"][1] * 100])
	for pid in summ:
		for k in BANDS:
			var v: float = summ[pid][k]
			var where := "in band" if v >= BANDS[k][0] and v <= BANDS[k][1] else ("BELOW" if v < BANDS[k][0] else "ABOVE")
			print("  %s %s: %d%% %s" % [pid, k, roundi(v * 100), where])
	if summ.has("hoarder") and summ.has("feaster"):
		var d: float = absf(summ["hoarder"]["min_food"] - summ["feaster"]["min_food"]) + absf(summ["hoarder"]["famine"] - summ["feaster"]["famine"]) + absf(summ["hoarder"]["near_miss"] - summ["feaster"]["near_miss"])
		print("Skill sensitivity (hoarder vs feaster: min food + famine + near-miss gaps): %.2f%s" % [d, "  <- food decisions barely matter" if d < 0.15 else ""])
	if a.has("emergence"): _dilemma_report(rows, pols)
	_art_price_report(rows, pols)
	_calibration(rows)
	_naturalness(rows, pols)
	_adaptation(rows, pols)
	_society_report(rows, pols)
	if a.has("baseline"): _baseline(summ)
	if a.has("emergence"):
		_divergence(rows)
		_facts(rows, order_rows)
		_m2_report(rows)
		_m3_report(rows)
		_m6_report(rows, order_rows, m6_rows)
	var allc: Array = []
	for r in rows: allc.append_array(r["forecasts"])
	if not allc.is_empty():
		var evn := 0.0
		var secs := 0.0
		for f in allc:
			evn += f["events"]
			secs += f["secs"]
		print("\nContract events (A2/A3): %.1f per contract, one per %.0f s of working time" % [evn / allc.size(), secs / maxf(1.0, evn)])
	var outs: Array = []
	for r in rows: outs.append_array(r["forecasts"].filter(func(f): return f["kind"] == "settle"))
	if not outs.is_empty():
		var sh := outs.filter(func(f): return f["first"] != "").size() / float(outs.size())
		print("\nOutposts interrupted at least once: %d%% of %d (band %d-%d%%) %s" % [roundi(sh * 100), outs.size(), OUTPOST_BAND[0] * 100, OUTPOST_BAND[1] * 100, "in band" if sh >= OUTPOST_BAND[0] and sh <= OUTPOST_BAND[1] else ("BELOW" if sh < OUTPOST_BAND[0] else "ABOVE")])
	var causes := {}
	for r in rows:
		for k in r["causes"]:
			var key: String = k.get_slice(" (", 0)
			causes[key] = causes.get(key, 0) + 1
	print("\nChallenges (met / failed / declined, per run):")
	for r in rows: print("  %s seed %d: %s" % [r["policy"], r["seed"], r["challenges"]])
	print("\nRivals (nemesis, its raids / other clans' raids, feud over, chiefs succeeded):")
	for r in rows: print("  %s seed %d: %-7s %d / %d  over %s  successions %d" % [r["policy"], r["seed"], r["nemesis"], r["nemesis_raids"], r["other_raids"], r["feud_over"], r["successions"]])
	print("\nThe first winter (kind, autumn choice -> winter deaths, min food, empty-store hours):")
	for r in rows:
		if r["winter_kind"] != "": print("  %s seed %d: %-6s %-38s -> deaths %d, min food %d%%, empty %.0fh, mood %d, packs %d, blizzards %d, held %d, cold hp %d, bitten %d" % [r["policy"], r["seed"], r["winter_kind"], r["autumn_pick"], r["winter_deaths"], roundi(r["winter_min_food"] * 100), r["winter_hungry_h"], r["winter_mood"], r["winter_packs"], r["winter_blizzards"], r["winter_held"], r["winter_cold_hp"], r["winter_bitten"]])
	print("\nWhat interrupted contracts (all runs):")
	var ks: Array = causes.keys()
	ks.sort_custom(func(x, y): return causes[x] > causes[y])
	for k in ks: print("  %3d  %s" % [causes[k], k])

## Forecast calibration (A0): of the contracts that were interrupted, how often the
## top-forecast reason was the first abort (the G1 floor: ~60%), and whether the risk read
## at sealing matches how often contracts were interrupted at all (pooled over policies;
## per reason: mean forecast chance vs how often it was the first abort).
## B2/D10: outcomes needed to compare the birth projection, current behavior and art-hand control.
func _art_price_report(rows: Array, pols: Array) -> void:
	print("\nArt-price experiment (%s; compare matched seeds across modes):" % a.get("art-price", "baseline"))
	for pid in pols:
		var rs: Array = rows.filter(func(r): return r["policy"] == pid)
		if rs.is_empty(): continue
		print("  %s: births %.1f, children end %.1f, food end %.0f, minimum food %.2f days, famine %d%%" % [pid, _mean(rs, "births"), _mean(rs, "children_end"), _mean(rs, "food_end"), _mean(rs, "min_food_days"), roundi(float(rs.filter(func(r): return r["famine"]).size()) * 100.0 / rs.size())])

func _calibration(rows: Array) -> void:
	var fcs: Array = []
	for r in rows: fcs.append_array(r["forecasts"])
	if fcs.is_empty():
		print("Forecast calibration: no contracts ended")
		return
	var hit: Array = fcs.filter(func(f): return f["first"] != "")
	var top := hit.filter(func(f): return f["top"] == f["first"]).size()
	var named := hit.filter(func(f): return f["named"]).size()
	print("\nForecast calibration (%d contracts ended, %d interrupted):" % [fcs.size(), hit.size()])
	if not hit.is_empty():
		var share := float(top) / hit.size()
		print("  top reason was the abort: %d%%%s; named in the words: %d%%" % [roundi(share * 100), "  <- below the 60% floor" if share < 0.6 else "", roundi(float(named) / hit.size() * 100)])
	for b in [[0.0, 0.3], [0.3, 0.6], [0.6, 1.01]]:
		var fb: Array = fcs.filter(func(f): return f["risk"] >= b[0] and f["risk"] < b[1])
		if fb.is_empty(): continue
		print("  risk %d-%d%%: %d contracts, forecast %d%%, interrupted %d%%" % [b[0] * 100, mini(100, b[1] * 100), fb.size(), roundi(_mean(fb, "risk") * 100), roundi(fb.filter(func(f): return f["first"] != "").size() * 100.0 / fb.size())])
	var kinds := {}
	for f in fcs: kinds[f["kind"]] = true
	for k in kinds:
		var fk: Array = fcs.filter(func(f): return f["kind"] == k)
		var ea: Array = fk.filter(func(f): return f["scores"].has("enemy_attack"))
		var ea_mean := 0.0
		for f in ea: ea_mean += float(f["scores"]["enemy_attack"])
		print("  %-9s %d contracts, forecast %d%%, interrupted %d%%; enemy_attack forecast %d%%, first abort %d%%" % [k, fk.size(), roundi(_mean(fk, "risk") * 100), roundi(fk.filter(func(f): return f["first"] != "").size() * 100.0 / fk.size()),
			roundi(ea_mean / maxf(1, ea.size()) * 100), roundi(ea.filter(func(f): return f["first"] == "enemy_attack").size() * 100.0 / maxf(1, ea.size()))])
	var ids := {}
	for f in fcs:
		for k in f["scores"]: ids[k] = true
	for k in ids:
		var with: Array = fcs.filter(func(f): return f["scores"].has(k))
		var mean := 0.0
		for f in with: mean += float(f["scores"][k])
		print("  %-17s forecast %3d%%, was the first abort %3d%% (%d contracts)" % [k, roundi(mean / with.size() * 100), roundi(with.filter(func(f): return f["first"] == k).size() * 100.0 / with.size()), with.size()])


## How far a metric may move before the canary speaks: shares (0..1) by an absolute step,
## counts by a share of their size (and at least `floor`).
const TOLERANCE := {"share": 0.26, "count": 0.35, "floor": 0.6}
const SHARES := ["near_miss", "famine", "min_food", "era2", "craft_gate"]

## G2, the balance canary: the summaries against a committed baseline (same runs, days,
## policies and map), or written anew with --write-baseline. Moves past TOLERANCE are
## printed and, on CI, raised as GitHub warning annotations. Never fails the run.
func _baseline(summ: Dictionary) -> void:
	var path: String = a["baseline"]
	var key := {"runs": a.get("runs", "4"), "days": a.get("days", "12"), "seed": a.get("seed", "1"), "map": a.get("map", "the_ford")}
	if a.has("write-baseline"):
		var f := FileAccess.open(path, FileAccess.WRITE)
		f.store_string(JSON.stringify({"_doc": "The balance canary's baseline (tools/metrics.gd --baseline, make_it_fun G2): per policy, the G1 summary of these runs. Refresh with --write-baseline after a change meant to move the balance.", "args": key, "policies": summ}, " ", false))
		f.close()
		print("\nBaseline written: %s" % path)
		return
	if not FileAccess.file_exists(path):
		print("\nBaseline: none at %s (write one with --write-baseline)" % path)
		return
	var base = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not base is Dictionary or base.get("args", {}) != key:
		print("\nBaseline: made with other runs (%s), not compared" % str(base.get("args", {}) if base is Dictionary else "?"))
		return
	var moved: Array = []
	for pid in summ:
		var b: Dictionary = base["policies"].get(pid, {})
		for k in summ[pid]:
			if not b.has(k): continue
			var now := float(summ[pid][k])
			var was := float(b[k])
			var lim: float = TOLERANCE["share"] if k in SHARES else maxf(float(TOLERANCE["floor"]), absf(was) * float(TOLERANCE["count"]))
			if absf(now - was) > lim: moved.append([pid, k, was, now])
	print("\nBalance canary against %s: %s" % [path, "no metric moved past its tolerance" if moved.is_empty() else "%d moved" % moved.size()])
	for m in moved:
		print("  %s %s: %.2f -> %.2f" % m)
		if OS.get_environment("GITHUB_ACTIONS") == "true": print("::warning title=Balance canary::%s %s moved from %.2f to %.2f" % m)

## A6: which dilemmas were actually posed, per policy and pooled across its runs.
func _dilemma_report(rows: Array, pols: Array) -> void:
	print("\nDilemmas fired (per policy; zero rows expose dormant content):")
	for pid in pols:
		var rs: Array = rows.filter(func(r): return r["policy"] == pid)
		if rs.is_empty(): continue
		var counts := {}
		for r in rs:
			for id in r.get("dilemma_fired", {}): counts[id] = int(counts.get(id, 0)) + int(r["dilemma_fired"][id])
		var ids: Array = counts.keys()
		ids.sort()
		print("  %s (%d runs): %s" % [pid, rs.size(), ", ".join(ids.map(func(id): return "%s %d" % [id, counts[id]])) if not ids.is_empty() else "none"])

func _mean(rs: Array, k: String) -> float:
	var t := 0.0
	for r in rs: t += float(r[k])
	return t / maxf(1.0, rs.size())

## One second of the naturalness sample (see NATURAL_BANDS).
func _natural(sim, nat: Dictionary) -> void:
	var night: bool = sim.is_day_part("night")
	var homes: Array = sim.settlements()
	for u in sim.living():
		if u.role == "child": continue
		nat["person_days"] += 1.0 / D.DAY_LEN
		var st: Dictionary = nat["u"].get(u.id, {"pos": u.pos, "type": "", "still": 0.0, "flagged": false})
		var jt: String = u.job.get("type", "")
		var moved: float = u.pos.distance_to(st["pos"])
		if jt in WORK_JOBS and not u.sleeping:
			nat["work"] += 1.0
			if moved > 3.0:
				nat["walk"] += 1.0
				if u.carry_amt == 0: nat["empty"] += 1.0
			if st["type"] in WORK_JOBS and st["type"] != jt: nat["switches"] += 1
			if moved < 2.0 and u.doing == "":
				st["still"] += 1.0
				if st["still"] >= STUCK_SECS and not st["flagged"]:
					st["flagged"] = true
					nat["stuck"] += 1
			else:
				st["still"] = 0.0
				st["flagged"] = false
		else:
			st["still"] = 0.0
			st["flagged"] = false
		if night and u.role == "" and homes.any(func(p): return p.distance_to(u.pos) < 260.0):
			nat["night"] += 1.0
			if not u.sleeping and sim.is_idle(u): nat["night_up"] += 1.0
		if jt != "": st["type"] = jt
		st["pos"] = u.pos
		nat["u"][u.id] = st
	var claimed := {}
	for u in sim.units:
		if not u.dead and u.job.has("node_id"): claimed[u.job["node_id"]] = true
	for n in sim.nodes_of("food"):
		if n.kind == "carcass" and (claimed.has(n.id) or not nat["kills"].has(n.id)): nat["kills"][n.id] = sim.time

## One second of the society sample (docs/society.md §14.1): what each grown-up's
## day goes to (asleep, at a meal, idle, walking at work, at work), which need their job
## serves (config/society.json jobs) and, for food, which source.
func _society(sim, soc: Dictionary) -> void:
	var JOBS: Dictionary = SOCIETY["jobs"]
	soc["n"] += 1
	for u in sim.living():
		soc["pop_s"] += 1.0
		if u.role == "child": continue
		soc["adult_s"] += 1.0
		var jt: String = u.job.get("type", "")
		var moved: float = u.pos.distance_to(soc["pos"].get(u.id, u.pos))
		soc["pos"][u.id] = u.pos
		var st := "work"
		if u.sleeping: st = "asleep"
		elif jt == "meal": st = "meal"
		elif sim.is_idle(u): st = "idle" # (idle acts and pastimes: crafts and rites taken up idly are leisure)
		elif moved > 3.0: st = "walk"
		soc["state"][st] = float(soc["state"].get(st, 0.0)) + 1.0
		if st != "walk" and st != "work": continue
		var key := jt + (":" + str(u.job.get("res", "")) if jt == "gather" else (":" + str(u.job.get("good", "")) if jt == "craft" else ""))
		var col: String = JOBS.get(key, JOBS.get(jt, "other"))
		soc["cols"][col] = float(soc["cols"].get(col, 0.0)) + 1.0
		if col == "food":
			var src := jt
			if jt == "gather":
				var nd = sim.node_by_id(int(u.job.get("node_id", -1)))
				src = "gather:" + (nd.kind if nd else (u.carry_kind if u.carry_kind != "" else "?"))
			elif jt == "field":
				var s = sim.struct_by_id(int(u.job.get("struct_id", -1)))
				src = "field:" + (s.type if s else "?")
			soc["src"][src] = float(soc["src"].get(src, 0.0)) + 1.0

## The families at a game's end (docs/families.md §6): how many households, their mean size,
## the largest's share of the people, the Gini over families and per head.
func _families(sim) -> Dictionary:
	var hs: Array = sim.fam.households()
	var n: int = sim.living().size()
	var big := 0
	for f in hs: big = maxi(big, sim.fam.living_members(f).size())
	return {"n": hs.size(), "size": float(n) / maxf(1.0, hs.size()), "largest": float(big) / maxf(1.0, n), "gini": sim.soc.gini(), "gini_head": sim.soc.gini_per_head()}

## The society report: per policy, a grown-up's day, the share of hands per need and food
## per hand-day by source, against what the calculator (tools/society_calc.gd) predicts.
func _society_report(rows: Array, pols: Array) -> void:
	print("\nSociety (docs/society.md §14.1; compare tools/society_calc.gd):")
	for pid in pols:
		var rs: Array = rows.filter(func(r): return r["policy"] == pid and r.has("society"))
		if rs.is_empty(): continue
		var st := {}
		var cols := {}
		var src := {}
		var fin := {}
		var fout := {}
		var adult_s := 0.0
		var pop_s := 0.0
		var secs := 0.0
		for r in rs:
			var s: Dictionary = r["society"]
			adult_s += s["adult_s"]
			pop_s += s["pop_s"]
			secs += s["n"]
			for k in s["state"]: st[k] = float(st.get(k, 0.0)) + s["state"][k]
			for k in s["cols"]: cols[k] = float(cols.get(k, 0.0)) + s["cols"][k]
			for k in s["src"]: src[k] = float(src.get(k, 0.0)) + s["src"][k]
			for k in s["ledger"]["in"]: fin[k] = float(fin.get(k, 0.0)) + s["ledger"]["in"][k]
			for k in s["ledger"]["out"]: fout[k] = float(fout.get(k, 0.0)) + s["ledger"]["out"][k]
		var adult_days := adult_s / D.DAY_LEN
		var per := func(k: String) -> float: return float(st.get(k, 0.0)) / maxf(1.0, adult_days)
		var jobs_s := float(st.get("walk", 0.0)) + float(st.get("work", 0.0))
		print("  %s: %.0f people on average, %.0f grown-ups" % [pid, pop_s / maxf(1.0, secs), adult_s / maxf(1.0, secs)])
		var fm: Array = rs.map(func(r): return r.get("families", {})).filter(func(x): return not x.is_empty())
		if not fm.is_empty():
			var avg := func(k: String) -> float:
				var t := 0.0
				for x in fm: t += float(x[k])
				return t / fm.size()
			print("    families at the end: %.0f households of %.1f on average, the largest %.0f%% of the people; Gini %.2f over families, %.2f per head" % [avg.call("n"), avg.call("size"), 100.0 * avg.call("largest"), avg.call("gini"), avg.call("gini_head")])
		print("    a grown-up's day (s of 90): asleep %.0f, meals %.0f, idle %.0f, walking at work %.0f, at work %.0f (h); the walk %.0f%% of work time" %
			[per.call("asleep"), per.call("meal"), per.call("idle"), per.call("walk"), per.call("work"), 100.0 * float(st.get("walk", 0.0)) / maxf(1.0, jobs_s)])
		var parts: Array = []
		for c in ["food", "shelter_warmth", "health", "safety", "order", "knowledge", "comfort_spirit", "other"]:
			parts.append("%s %.0f%%" % [c, 100.0 * float(cols.get(c, 0.0)) / maxf(1.0, jobs_s)])
		print("    share of hands (of time in jobs): " + ", ".join(parts) + "; idle %.0f%% of waking time" % (100.0 * float(st.get("idle", 0.0)) / maxf(1.0, adult_s - float(st.get("asleep", 0.0)))))
		var own := 0.0
		var food_hand_days := float(cols.get("food", 0.0)) / D.DAY_LEN
		var lines: Array = []
		var keys: Array = fin.keys()
		keys.sort_custom(func(x, y): return fin[x] > fin[y])
		for k in keys:
			var hd := float(src.get(k, 0.0)) / D.DAY_LEN
			if k.begins_with("gather:") or k.begins_with("field:") or k == "pens" or k.begins_with("idle:"): own += fin[k]
			lines.append("%s %.0f%s" % [k, fin[k], (" (%.1f a hand-day)" % (fin[k] / hd)) if hd > 0.05 else ""])
		print("    food in: " + ", ".join(lines))
		var outs: Array = []
		for k in fout: outs.append("%s %.0f" % [k, fout[k]])
		print("    food out: " + ", ".join(outs))
		var eaten := float(fout.get("eaten", 0.0))
		var c_day := eaten / maxf(1.0, pop_s / D.DAY_LEN)
		var r_meas := (own / maxf(0.01, food_hand_days)) / (eaten / maxf(0.01, adult_days)) if eaten > 0.0 else 0.0
		var mfd := 0.0
		var sh := 0.0
		for r in rs:
			mfd += float(r.get("min_food_days", 0.0))
			sh += float(r.get("short_hours", 0.0))
		var wl: Array = rs.map(func(r): return r["society"].get("wealth", {})).filter(func(x): return not x.is_empty())
		if not wl.is_empty():
			var wv := 0.0
			var ov := 0.0
			var sv := 0.0
			for x in wl:
				wv += float(x["wealth"])
				ov += float(x["output"])
				sv += float(x["standard"])
			print("    at the end: wealth %.0f, output %.1f a head a day, standard %.2f" % [wv / wl.size(), ov / wl.size(), sv / wl.size()])
		var tl: Array = rs.map(func(r): return r["society"].get("tools", {})).filter(func(x): return not x.is_empty() and float(x["cov"]) >= 0.0)
		if not tl.is_empty():
			var cov := 0.0
			var mult := 0.0
			var mk := 0.0
			for x in tl:
				cov += float(x["cov"])
				mult += float(x["mult"])
				mk += float(x["makers"])
			print("    tools at the end (%d of %d runs with the tech): coverage %.2f, work x%.2f, toolmakers %.1f" % [tl.size(), rs.size(), cov / tl.size(), mult / tl.size(), mk / tl.size()])
		print("    food in store at its lowest: %.2f days of eating; hours under half a day's food: %.1f a run" % [mfd / rs.size(), sh / rs.size()])
		print("    c %.2f food a person-day; R %.2f (own food a food hand-day / food eaten a grown-up-day); food share %.0f%%, 1/R %.0f%%" %
			[c_day, r_meas, 100.0 * float(cols.get("food", 0.0)) / maxf(1.0, jobs_s), 100.0 / maxf(0.01, r_meas)])

## The naturalness report: per policy, the mean of each measure against its band.
func _naturalness(rows: Array, pols: Array) -> void:
	print("\nNaturalness (do people act like people? bands in NATURAL_BANDS):")
	for pid in pols:
		var rs: Array = rows.filter(func(r): return r["policy"] == pid and r.has("natural"))
		if rs.is_empty(): continue
		var parts: Array = []
		for k in NATURAL_BANDS:
			var v := 0.0
			for r in rs: v += float(r["natural"][k])
			v /= rs.size()
			var b: Array = NATURAL_BANDS[k]
			parts.append("%s %.2f%s" % [k, v, "" if v >= b[0] and v <= b[1] else (" LOW" if v < b[0] else " HIGH")])
		print("  %-8s %s" % [pid, ", ".join(parts)])

## The adaptation report (docs/simulation.md §14.8, §14.9): does the tribe learn from what
## strikes it, and does word of it get round? Per policy, over its games:
##   repeat  the share of beasts' kills made by a beast that had killed before (what memory
##           and the hunt can prevent; a first kill can't be foreseen)
##   news_s  the median game seconds for news to become common talk where it happened
##   never   the share of news forgotten before it became common talk
## with the hunts called and the beasts slain after one. Out of band is a warning (CI
## annotation), never a failure; n/a with fewer than ADAPT_MIN kills or pieces of news.
const ADAPT_BANDS := {"repeat": [0.0, 0.45], "news_s": [0.0, 90.0], "never": [0.0, 0.5]}
const ADAPT_MIN := 5
func _adaptation(rows: Array, pols: Array) -> void:
	print("\nAdaptation (remembered danger and gossip; bands in ADAPT_BANDS):")
	for pid in pols:
		var rs: Array = rows.filter(func(r): return r["policy"] == pid and r.has("adapt"))
		if rs.is_empty(): continue
		var kills := 0
		var repeats := 0
		var hunts := 0
		var slain := 0
		var secs: Array = []
		var news := 0
		var took := {}
		for r in rs:
			var x: Dictionary = r["adapt"]
			kills += int(x["beast_kills"])
			repeats += int(x["repeat_kills"])
			hunts += int(x["hunts"])
			slain += int(x["hunted_slain"])
			secs.append_array(x["news_secs"])
			news += int(x["news_n"])
			for id in x.get("habits", {}): took[id] = int(took.get(id, 0)) + 1
		secs.sort()
		var vals := {"repeat": float(repeats) / kills if kills >= ADAPT_MIN else NAN,
			"news_s": float(secs[secs.size() / 2]) if secs.size() >= ADAPT_MIN else NAN,
			"never": float(news - secs.size()) / news if news >= ADAPT_MIN else NAN}
		var parts: Array = []
		for k in ADAPT_BANDS:
			var v: float = vals[k]
			var b: Array = ADAPT_BANDS[k]
			var tag := "" if is_nan(v) or (v >= b[0] and v <= b[1]) else (" LOW" if v < b[0] else " HIGH")
			parts.append("%s %s%s" % [k, _f(v), tag])
			if tag != "": _warn("Adaptation", "%s %s is %s (band %s-%s)" % [pid, k, _f(v), b[0], b[1]])
		print("  %-8s %s; beast kills %d (%d repeats), hunts %d, hunted beasts slain %d, news %d; habits taken up %s of %d games" % [pid, ", ".join(parts), kills, repeats, hunts, slain, news, str(took) if not took.is_empty() else "none", rs.size()])

# ------------------------------------------------------------ emergence (VISION.md §4, vision_plan phase 5)
## The needs whose share of the hands the emergence reports read (config/society.json jobs columns).
const NEED_COLS := ["food", "shelter_warmth", "health", "safety", "order", "knowledge", "comfort_spirit"]
## How far apart games must grow (the divergence report): `between`, the mean distance of the
## structure between games of different groups (policy x land); `ratio`, that over the mean
## distance between games of one group (seeds alone): the policies and lands must matter more
## than chance. Distances are root-mean-square over STRUCTURE's features, each 0..1.
const DIVERGENCE_BANDS := {"between": [0.05, 0.6], "ratio": [1.25, 1e9]}
## The structure a game ends with: shares of the hands (the second half's mean), the purses'
## Gini, the largest household's share of occupied offices, methods held (of METHODS_FULL), size (log, a thousand = 1), war (raids
## suffered and wars sealed, w / (w + 3)).
const STRUCTURE := ["food", "order", "safety", "knowledge", "comfort_spirit", "shelter_warmth", "gini", "elite", "methods", "size", "war"]
const METHODS_FULL := 20.0
## The fewest points a fact needs before it is judged (else n/a).
const FACT_MIN := 5

## One day's sample: size, methods, the share of the hands per need since the last sample
## (from the society sample's running sums), the purses' Gini, the share households keep,
## food's shortfall, wealth and the raids suffered so far.
func _day_sample(sim, soc: Dictionary, daily: Array, nat: Dictionary, raid_probe: Dictionary) -> void:
	var cum: Dictionary = soc["cols"].duplicate()
	var prev: Dictionary = daily[-1]["cum"] if not daily.is_empty() else {}
	var prev_day: Dictionary = daily[-1] if not daily.is_empty() else {}
	var prev_plans := int(prev_day.get("raid_plans_total", 0))
	var prev_candidates := int(prev_day.get("raid_candidates_total", 0))
	var prev_profitable := int(prev_day.get("raid_profitable_total", 0))
	var prev_launched := int(prev_day.get("raid_launched_total", 0))
	var prev_successful := int(prev_day.get("raid_successful_total", 0))
	var prev_work := float(daily[-1].get("work_seconds", 0.0)) if not daily.is_empty() else 0.0
	var prev_walk := float(daily[-1].get("walk_seconds", 0.0)) if not daily.is_empty() else 0.0
	var work_seconds := float(nat["work"]) - prev_work
	var walk_seconds := float(nat["walk"]) - prev_walk
	var d := {}
	var tot := 0.0
	for k in cum:
		d[k] = float(cum[k]) - float(prev.get(k, 0.0))
		tot += d[k]
	var share := {}
	for k in NEED_COLS: share[k] = float(d.get(k, 0.0)) / tot if tot > 0.0 else -1.0
	var raided := 0
	for id in sim.rivals.clans: raided += sim.rivals.clans[id].get("ledger", []).filter(func(e): return e["kind"] == "raided").size()
	var office_families := {}
	var occupied_offices := 0
	for role in sim.vice:
		var holder = sim.unit_by_id(int(sim.vice[role]))
		if holder == null or holder.dead or holder.gone or holder.family_id < 0: continue
		occupied_offices += 1
		office_families[holder.family_id] = int(office_families.get(holder.family_id, 0)) + 1
	var office_capture := -1.0
	if occupied_offices > 0:
		for family_id in office_families: office_capture = maxf(office_capture, float(office_families[family_id]) / occupied_offices)
	var short: Dictionary = sim.soc.shortfalls()
	var disaster_t := maxf(float(sim.flags.get("disaster_t", -1.0)), float(sim.flags.get("flood_active", -1.0)))
	daily.append({"day": sim.day(), "time": sim.time, "season": (sim.hz.year() - 1) * 4 + sim.hz.season_idx(), "pop": sim.living().size(), "home": sim.people_of(D.VILLAGE).size(), "level": sim.soc.level(), "methods": sim.techs.keys().filter(func(t): return sim.techs[t]).size(),
		"share": share, "walk_share": walk_seconds / work_seconds if work_seconds > 0.0 else -1.0, "work_seconds": nat["work"], "walk_seconds": nat["walk"],
		"gini": sim.soc.gini(), "keep": sim.soc.keep_now(), "office_capture": office_capture, "occupied_offices": occupied_offices, "short_food": float(short.get("food", 0.0)), "short_health": float(short.get("health", 0.0)), "disaster_t": disaster_t,
		"wealth": sim.soc.wealth(), "safety": sim.soc.safety_coverage(), "raided": raided,
		"raid_plans": int(raid_probe["plans"]) - prev_plans, "raid_candidates": int(raid_probe["candidates"]) - prev_candidates,
		"raid_profitable": int(raid_probe["profitable"]) - prev_profitable, "raid_launched": int(raid_probe["launched"]) - prev_launched,
		"raid_successful": int(raid_probe["successful"]) - prev_successful, "raid_plans_total": raid_probe["plans"], "raid_candidates_total": raid_probe["candidates"],
		"raid_profitable_total": raid_probe["profitable"], "raid_launched_total": raid_probe["launched"], "raid_successful_total": raid_probe["successful"], "cum": cum})

## The game's structure at its end (STRUCTURE), each feature 0..1.
func _structure(sim, daily: Array, r: Dictionary) -> Dictionary:
	var half: Array = daily.slice(daily.size() / 2).filter(func(x): return float(x["share"]["food"]) >= 0.0)
	var st := {}
	for k in NEED_COLS:
		var v := 0.0
		for x in half: v += float(x["share"][k])
		st[k] = v / maxf(1.0, half.size())
	st["gini"] = sim.soc.gini()
	var office_capture := 0.0
	var office_samples := 0
	for x in half:
		if float(x["office_capture"]) < 0.0: continue
		office_capture += float(x["office_capture"])
		office_samples += 1
	st["elite"] = office_capture / office_samples if office_samples > 0 else 0.0
	st["methods"] = clampf(float(daily[-1]["methods"]) / METHODS_FULL, 0.0, 1.0) if not daily.is_empty() else 0.0
	st["size"] = clampf(log(1.0 + r["alive"]) / log(1000.0), 0.0, 1.0)
	var w: float = float(daily[-1]["raided"]) if not daily.is_empty() else 0.0
	if pol_kind_war(r): w += float(r["sealed"]) # (a warlike policy's contracts are wars)
	st["war"] = w / (w + 3.0)
	return st

## Whether this game's policy seals war contracts (its sealed contracts are wars).
func pol_kind_war(r: Dictionary) -> bool:
	return "war" in _load_policy(r["policy"]).get("contracts", {}).get("kinds", [])

func _dist(x: Dictionary, y: Dictionary) -> float:
	var t := 0.0
	for k in STRUCTURE: t += pow(float(x[k]) - float(y[k]), 2.0)
	return sqrt(t / STRUCTURE.size())

## A warning annotation on CI, a line here (the emergence reports never fail a run).
func _warn(title: String, text: String) -> void:
	print("  <- " + text)
	if OS.get_environment("GITHUB_ACTIONS") == "true": print("::warning title=%s::%s" % [title, text])

## The divergence report (VISION.md §4): the structure of each group (policy x land), how far
## apart the groups are against how far seeds alone set games apart, and the bands.
func _divergence(rows: Array) -> void:
	var rs: Array = rows.filter(func(r): return r.has("structure"))
	var groups := {}
	for r in rs:
		var g := "%s/%s" % [r["policy"], r["land"]]
		if not groups.has(g): groups[g] = []
		groups[g].append(r)
	print("\nDivergence (VISION.md §4): the structure each group ends with (mean of its runs)")
	print("  %-22s %s" % ["group", "  ".join(STRUCTURE.map(func(k): return "%6s" % str(k).left(6)))])
	for g in groups:
		var line: Array = []
		for k in STRUCTURE:
			var v := 0.0
			for r in groups[g]: v += float(r["structure"][k])
			line.append("%6.2f" % (v / groups[g].size()))
		print("  %-22s %s" % [g, "  ".join(line)])
	var within := []
	var between := []
	for i in rs.size():
		for j in range(i + 1, rs.size()):
			var same: bool = rs[i]["policy"] == rs[j]["policy"] and rs[i]["land"] == rs[j]["land"]
			(within if same else between).append(_dist(rs[i]["structure"], rs[j]["structure"]))
	if groups.size() < 2 or between.is_empty():
		print("  n/a: one group only (give several --policies or --lands)")
		return
	var mb: float = between.reduce(func(s, x): return s + x, 0.0) / between.size()
	var mw: float = within.reduce(func(s, x): return s + x, 0.0) / within.size() if not within.is_empty() else -1.0
	var ratio := mb / mw if mw > 0.0 else -1.0
	print("  distance between groups %.3f (%d pairs), within a group %s (%d pairs): ratio %s" % [mb, between.size(), ("%.3f" % mw) if mw >= 0.0 else "n/a", within.size(), ("%.2f" % ratio) if ratio >= 0.0 else "n/a (one run a group)"])
	var b: Array = DIVERGENCE_BANDS["between"]
	if mb < b[0]: _warn("Divergence", "the groups end too alike: distance %.3f, band %.2f-%.2f (the rules too narrow, or a hidden script decides)" % [mb, b[0], b[1]])
	elif mb > b[1]: _warn("Divergence", "the groups end too far apart: distance %.3f, band %.2f-%.2f" % [mb, b[0], b[1]])
	else: print("  between groups: in band (%.2f-%.2f)" % [b[0], b[1]])
	if ratio >= 0.0:
		if ratio < float(DIVERGENCE_BANDS["ratio"][0]): _warn("Divergence", "policies and lands matter little more than chance: ratio %.2f, at least %.2f wanted" % [ratio, DIVERGENCE_BANDS["ratio"][0]])
		else: print("  ratio: in band (at least %.2f)" % DIVERGENCE_BANDS["ratio"][0])

## Pearson's correlation of two series (NAN with fewer than FACT_MIN points or no spread).
func _corr(xs: Array, ys: Array) -> float:
	var n := xs.size()
	if n < FACT_MIN: return NAN
	var mx := 0.0
	var my := 0.0
	for i in n:
		mx += xs[i]
		my += ys[i]
	mx /= n
	my /= n
	var sxy := 0.0
	var sxx := 0.0
	var syy := 0.0
	for i in n:
		sxy += (xs[i] - mx) * (ys[i] - my)
		sxx += pow(xs[i] - mx, 2.0)
		syy += pow(ys[i] - my, 2.0)
	if sxx < 1e-9 or syy < 1e-9: return NAN
	return sxy / sqrt(sxx * syy)

## Food-share fact: only games reaching a higher home-society level are eligible. Others
## are n/a, so short band runs cannot fail a long-run development fact.
func _food_methods_corr(rows: Array) -> Array:
	var total := 0.0
	var n := 0
	var reached := 0
	for r in rows:
		var ds: Array = r["daily"].filter(func(x): return float(x["share"]["food"]) >= 0.0)
		if ds.size() < FACT_MIN: continue
		var first_rank := _society_level_rank(str(ds[0]["level"]))
		var advanced := ds.any(func(x): return _society_level_rank(str(x["level"])) > first_rank)
		if not advanced: continue
		reached += 1
		var c := _corr(ds.map(func(x): return float(x["methods"])), ds.map(func(x): return float(x["share"]["food"])))
		if is_nan(c): continue
		total += c
		n += 1
	return [total / n if n > 0 else NAN, n, reached]

## Society levels in the configured order of their population scale.
func _society_level_rank(id: String) -> int:
	var levels: Array = SOCIETY["levels"].keys()
	levels.sort_custom(func(x, y): return float(SOCIETY["levels"][x]["N"]) < float(SOCIETY["levels"][y]["N"]))
	return levels.find(id)

## The mean of the games' correlations of two daily series (NAN where none could be judged).
func _mean_corr(rows: Array, fx: Callable, fy: Callable) -> Array:
	var t := 0.0
	var n := 0
	for r in rows:
		var ds: Array = r["daily"].filter(func(x): return float(x["share"]["food"]) >= 0.0)
		var c := _corr(ds.map(fx), ds.map(fy))
		if is_nan(c): continue
		t += c
		n += 1
	return [t / n if n > 0 else NAN, n]

## The stylized-facts check (VISION.md §4): history's shapes in the games' own daily samples.
## Each fact holds, fails (a warning on CI) or is n/a where the games are too short to say.
func _facts(rows: Array, order_rows: Array = []) -> void:
	var rs: Array = rows.filter(func(r): return r.has("daily"))
	print("\nStylized facts (VISION.md §4, over %d games):" % rs.size())
	var facts: Array = []
	# food's share of the hands falls as methods arrive; judge only games that progress a level
	var f1 := _food_methods_corr(rs)
	facts.append(["food's share of the hands falls as methods arrive", "corr(methods, food share) %s in %d correlations; next society level reached in %d/%d games" % [_f(f1[0]), f1[1], f1[2], rs.size()], NAN if is_nan(f1[0]) else (1.0 if f1[0] < 0.0 else 0.0)])
	# order costs more past face-to-face size
	var small: Array = []
	var large: Array = []
	for r in rs + order_rows:
		for x in r["daily"]:
			if float(x["share"]["order"]) < 0.0: continue
			if int(x["pop"]) < 50: small.append(float(x["share"]["order"]))
			elif int(x["pop"]) >= 150: large.append(float(x["share"]["order"]))
	var ok2 := NAN if small.size() < FACT_MIN or large.size() < FACT_MIN else (1.0 if _avg(large) > _avg(small) else 0.0)
	facts.append(["order costs more past face-to-face size", "order's share under 50 people %s (%d days), past 150 %s (%d days)" % [_f(_avg(small)), small.size(), _f(_avg(large)), large.size()], ok2])
	var walks := {}
	for r in rs:
		for x in r["daily"]:
			if float(x.get("walk_share", -1.0)) < 0.0: continue
			var level := str(x["level"])
			if not walks.has(level): walks[level] = []
			walks[level].append(float(x["walk_share"]))
	var levels: Array = walks.keys()
	levels.sort()
	print("  walk share by society level (measured work time):")
	for level in levels: print("    %-8s %s (%d daily samples)" % [level, _f(_avg(walks[level])), walks[level].size()])
	# growth presses against the land: food is shorter when growth stalls
	var stalled: Array = []
	var growing: Array = []
	for r in rs:
		var ds: Array = r["daily"]
		for i in range(1, ds.size()):
			(stalled if int(ds[i]["pop"]) <= int(ds[i - 1]["pop"]) else growing).append(float(ds[i]["short_food"]))
	var ok3 := NAN if stalled.size() < FACT_MIN or growing.size() < FACT_MIN else (1.0 if _avg(stalled) > _avg(growing) else 0.0)
	facts.append(["growth presses against the land", "food short %s on days growth stalls (%d), %s on days it grows (%d)" % [_f(_avg(stalled)), stalled.size(), _f(_avg(growing)), growing.size()], ok3])
	# richer places draw raiders
	var wx: Array = []
	var ry: Array = []
	for r in rs:
		if r["daily"].is_empty(): continue
		var w := 0.0
		for x in r["daily"]: w += float(x["wealth"])
		wx.append(w / r["daily"].size())
		ry.append(float(r["daily"][-1]["raided"]) / maxf(1.0, float(r["days"])))
	var c4 := _corr(wx, ry)
	facts.append(["richer places draw raiders", "corr(wealth, raids a day) %s over %d games" % [_f(c4), wx.size()], NAN if is_nan(c4) else (1.0 if c4 > 0.0 else 0.0)])
	# inequality grows with the share households keep
	var f5 := _mean_corr(rs, func(x): return float(x["keep"]), func(x): return float(x["gini"]))
	facts.append(["inequality grows with private keep", "corr(keep, Gini) %s in %d games" % [_f(f5[0]), f5[1]], NAN if is_nan(f5[0]) else (1.0 if f5[0] > 0.0 else 0.0)])
	for f in facts:
		var verdict := "n/a (too little to judge)" if is_nan(f[2]) else ("holds" if f[2] > 0.5 else "FAILS")
		print("  %-50s %-10s %s" % [f[0], verdict, f[1]])
		if verdict == "FAILS": _warn("Stylized fact", "%s fails: %s" % [f[0], f[1]])

## M2 detectors over the daily series. Overshoot needs a 15% fall from the running peak
## with no later recorded flood or declared disaster. Poverty-trap coverage compares the
## first and last sample of each season, reversing the model's shortfall benefit curve.
func _m2_measures(daily: Array) -> Dictionary:
	var out := {"m2_overshoot": false, "m2_overshoot_peak": 0, "m2_overshoot_low": 0, "m2_overshoot_day": -1,
		"m2_trap_seasons": 0, "m2_sampled_seasons": 0, "m2_food_delta": 0.0, "m2_health_delta": 0.0}
	var peak := 0
	var peak_time := -1.0
	for x in daily:
		var pop := int(x["pop"])
		if pop > peak:
			peak = pop
			peak_time = float(x["time"])
			continue
		if peak > 0 and float(pop) <= float(peak) * 0.85 and float(x["disaster_t"]) <= peak_time:
			out["m2_overshoot"] = true
			out["m2_overshoot_peak"] = peak
			out["m2_overshoot_low"] = pop
			out["m2_overshoot_day"] = int(x["day"])
			break
	var seasons := {}
	for x in daily:
		var key := int(x["season"])
		if not seasons.has(key): seasons[key] = []
		seasons[key].append(x)
	for key in seasons:
		var samples: Array = seasons[key]
		if samples.size() < 2: continue
		var food_delta := _m2_coverage(float(samples[-1]["short_food"])) - _m2_coverage(float(samples[0]["short_food"]))
		var health_delta := _m2_coverage(float(samples[-1]["short_health"])) - _m2_coverage(float(samples[0]["short_health"]))
		out["m2_sampled_seasons"] += 1
		out["m2_food_delta"] += food_delta
		out["m2_health_delta"] += health_delta
		if food_delta < 0.0 and health_delta < 0.0: out["m2_trap_seasons"] += 1
	return out

## shortfalls() stores 1 - benefit(coverage); invert the curve to recover coverage.
func _m2_coverage(shortfall: float) -> float:
	return 1.0 - sqrt(clampf(shortfall, 0.0, 1.0))

## M2's town-scale loops: incidents of population overshoot and co-declining food/health
## coverage. These are descriptive detectors, not balance warnings.
func _m2_report(rows: Array) -> void:
	if rows.is_empty(): return
	var overshoots: Array = rows.filter(func(r): return bool(r["m2_overshoot"]))
	print("\nM2 loops:")
	print("  population overshoot (15%% fall from peak without a later disaster): %d/%d runs" % [overshoots.size(), rows.size()])
	for r in overshoots:
		print("    %s seed %d: %d to %d people by day %d" % [r["policy"], r["seed"], r["m2_overshoot_peak"], r["m2_overshoot_low"], r["m2_overshoot_day"]])
	var seasons := 0
	var traps := 0
	var food_delta := 0.0
	var health_delta := 0.0
	var office_capture: Array = []
	var occupied_offices: Array = []
	for r in rows:
		seasons += int(r["m2_sampled_seasons"])
		traps += int(r["m2_trap_seasons"])
		food_delta += float(r["m2_food_delta"])
		health_delta += float(r["m2_health_delta"])
		for x in r["daily"]:
			if float(x["office_capture"]) < 0.0: continue
			office_capture.append(float(x["office_capture"]))
			occupied_offices.append(float(x["occupied_offices"]))
	var n := maxf(1.0, float(seasons))
	print("  poverty trap proxy (food and health coverage both fell across a sampled season): %d/%d seasons; mean coverage changes %.3f food, %.3f health" % [traps, seasons, food_delta / n, health_delta / n])
	if not office_capture.is_empty(): print("  elite capture: mean largest-household share %.2f across %d daily samples (mean %.2f offices occupied)" % [_avg(office_capture), office_capture.size(), _avg(occupied_offices)])

## M3: count every raid band the clans priced, plus profitable plans, bands launched, and
## clan-days with food theft or torching. The daily correlations separate pressure and effects.
func _m3_report(rows: Array) -> void:
	if rows.is_empty(): return
	var plans := 0
	var candidates := 0
	var profitable := 0
	var deterred := 0
	var launched := 0
	var successful := 0
	var torched := 0
	var size_sum := 0.0
	var net_sum := 0.0
	var food := 0.0
	for r in rows:
		plans += int(r["m3_plan_evaluations"])
		candidates += int(r["m3_candidate_bands"])
		profitable += int(r["m3_profitable_plans"])
		deterred += int(r["m3_deterred_plans"])
		launched += int(r["m3_launched"])
		successful += int(r["m3_successful_raids"])
		torched += int(r["m3_torched_raid_days"])
		size_sum += float(r["m3_mean_band_size"]) * int(r["m3_candidate_bands"])
		net_sum += float(r["m3_mean_candidate_net"]) * int(r["m3_candidate_bands"])
		food += float(r["m3_food_stolen"])
	var n := maxf(1.0, float(candidates))
	print("\nM3 raid pressure:")
	print("  %d plans priced (%d profitable, %d deterred); %d candidate bands weighed (mean size %.1f, mean net %.1f); %d bands launched; %d clan-days with theft or torch (%d torched), %.1f food taken" % [plans, profitable, deterred, candidates, size_sum / n, net_sum / n, launched, successful, torched, food])
	var wealth_candidates := _mean_corr(rows, func(x): return float(x["wealth"]), func(x): return float(x["raid_candidates"]))
	var wealth_profitable := _mean_corr(rows, func(x): return float(x["wealth"]), func(x): return float(x["raid_profitable"]))
	var safety_effects := _mean_corr(rows, func(x): return float(x["safety"]), func(x): return float(x["raid_successful"]))
	print("  mean within-game daily corr: wealth / candidate bands %s (%d games), wealth / profitable plans %s (%d), safety coverage / successful raid effects %s (%d)" % [_f(wealth_candidates[0]), wealth_candidates[1], _f(wealth_profitable[0]), wealth_profitable[1], _f(safety_effects[0]), safety_effects[1]])

## M6: the M1 village fixture gives town-scale pause/dilemma cadence; a 320-person cohort
## gives naturalness at 300+. Normal runs supply time-to-town for the headline.
func _m6_report(rows: Array, town_rows: Array, large_rows: Array) -> void:
	if not town_rows.is_empty():
		var hours := 0.0
		var dilemmas := 0
		var pauses := 0
		var fired := {}
		for r in town_rows:
			hours += float(r["days"]) * 24.0
			dilemmas += int(r["dilemmas"])
			pauses += int(r["dilemmas"] + r["feats"] + r["interrupts"] + r["crises"])
			for id in r["dilemma_fired"]: fired[id] = int(fired.get(id, 0)) + int(r["dilemma_fired"][id])
		var ids: Array = fired.keys()
		ids.sort()
		print("\nM6 town-scale cadence (160-person village, no order institutions): %.2f dilemmas/h, %.2f pauses/h over %d fixture runs" % [dilemmas / maxf(1.0, hours), pauses / maxf(1.0, hours), town_rows.size()])
		print("  fired dilemmas: %s" % (", ".join(ids.map(func(id): return "%s %d" % [id, fired[id]])) if not ids.is_empty() else "none"))
	if not large_rows.is_empty():
		var valid: Array = large_rows.filter(func(r): return int(r["m6_population_min"]) >= 300 and r.has("natural"))
		print("\nM6 naturalness at 300+ (320-person cohort, %d/%d runs stayed above 300):" % [valid.size(), large_rows.size()])
		for k in NATURAL_BANDS:
			var values: Array = valid.map(func(r): return float(r["natural"][k]))
			var v := _avg(values)
			var b: Array = NATURAL_BANDS[k]
			print("  %-12s %s%s" % [k, _f(v), "" if is_nan(v) or (v >= b[0] and v <= b[1]) else (" LOW" if v < b[0] else " HIGH")])
	var towns: Array = rows.filter(func(r): return int(r["town_day"]) >= 0)
	var cities: Array = rows.filter(func(r): return int(r["city_day"]) >= 0)
	print("\nM6 time-to-town: %d/%d normal runs, mean day %s; City: %d/%d runs" % [towns.size(), rows.size(), _f(_avg(towns.map(func(r): return float(r["town_day"])))), cities.size(), rows.size()])
	for r in rows:
		var lacks: Array = r.get("city_lacks", [])
		if int(r["city_day"]) >= 0 or lacks.is_empty(): continue
		print("  City not reached (%s, seed %d): %s — food-store gate is the tribe's, people/beds/buildings are the home settlement's" % [r["policy"], int(r["seed"]), ", ".join(lacks)])

func _avg(xs: Array) -> float:
	return xs.reduce(func(s, x): return s + x, 0.0) / xs.size() if not xs.is_empty() else NAN

func _f(x: float) -> String:
	return "n/a" if is_nan(x) else "%.2f" % x
