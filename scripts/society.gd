## The society model in the game (docs/society.md), owned by the
## simulation as `sim.soc`. For now it is the Steward's allocation: where the next idle hand
## goes. Every choice is a need, weighed as the model weighs it (§8):
##   weight = V(need) x N x the actual rise in benefit one more hand gives
## where V is the channels' values times the need's impact (config/society.json values,
## impact) and benefit is concave in coverage (society_model.gd). Needs kept as a stock (food,
## wood, stone, herbs, ore, lore) are covered by the stock plus what the hands already on them
## will bring, against the Steward's target (rules.json vice.steward needs); needs met by hands
## (crafts, rites, building) by the hands on them against the model's hands per head for the
## tribe's level. Food reads two windows: today, and the worst day until the end of the next
## winter (the stores spoiling, today's food hands held there). The Steward places the idle one
## by one, the greatest weight first, each placement counted before the next. Rates per
## hand-day are measured as the game runs (config `work.rates` until then). Pure reads of the
## sim plus its own small state; deterministic (no RNG).
extends RefCounted

const D = preload("res://scripts/data.gd")
const E = preload("res://scripts/entities.gd")
const M = preload("res://scripts/society_model.gd")

var S: Dictionary = preload("res://scripts/config.gd").load_cfg("society")
var GOODS: Dictionary = S["goods"].duplicate() # good id -> its config (the _doc key left out)

var sim
var rate := {} # resource -> food (or wood...) a full-time hand brings in a day, measured
var trip_avg := {} # choice -> the mean share of a trip's time spent at the work, of those at it (trip_share)
var _trip_s := {} # choice -> [share-seconds, seconds] since the last measure
var income := {} # resource -> what actually comes in a day, measured (the persistence forecast: today's allocation held)
var _yield := {} # resource -> amount brought in since the last measure
var _hand_s := {} # resource -> hand-seconds spent on it since the last measure
var market := {} # traded good -> its price now (households stage 4: _trade_prices)
var public_purse := 0.0 # the commons' share of the work's worth: tribute (households stage 2)
var new_food_kind := "" # where a new food hand would go, from the last weights() (risk_cost)
var risk := {} # choice ("food:<kind>" for food) -> share of a life a full-time hand loses at it a day, measured (households.risk)
var _hurt := {} # choice -> share of a life lost at it since the last measure
var _risk_s := {} # choice -> hand-seconds at it since the last measure
var _measure_t := 0.0
var placed := {} # choice -> hands placed this round (counted before the next)
var avg_hands := {} # choice -> hands on it, averaged over the last avg_secs (short jobs, like a carving, come and go)
var avg_users := {} # good -> hands at the work it serves (its `uses`), averaged like avg_hands: who wants a tool
var last := {} # choice -> weight, the last round (for a game master and the HUD)
var _cache_trend: Array = [] # sampled coverage/prices for the HUD only; rebuilt after load
var _cache_trend_day := -1
var _cache_work_secs := 0.0
var _cache_walk_secs := 0.0

func _init(s) -> void:
	sim = s
	GOODS.erase("_doc")

## A work knob (config/society.json work) for the challenge level now: work.by_challenge
## [hz.level] overrides the defaults, as director.json's levels do (make_it_fun.md G: the
## designer's knobs, measured against the G1 bands).
func work_val(key: String):
	var by: Dictionary = S["work"].get("by_challenge", {}).get(sim.hz.level, {})
	return by[key] if by.has(key) else S["work"][key]

## How well u knows the method a kind of work needs (model §3: `known`): 1 if they know it
## (evo.knows), else work.known while they learn; 1 for work with no method listed.
func known_mult(u: E.Unit, work: String) -> float:
	var m: Dictionary = S["work"]["methods"]
	if not m.has(work) or work == "_doc" or not sim.has_tech(str(m[work])): return 1.0
	return 1.0 if sim.evo.knows(u, str(m[work])) else float(S["work"]["known"])

## A need's value per person: its channels' values times its impact on them (model §8).
func value(need: String) -> float:
	var v := 0.0
	var imp: Dictionary = S["impact"].get(need, {})
	for ch in imp: v += float(S["values"][ch]) * float(imp[ch])
	return v

## What a full-time hand brings in a day of `res` (measured; the config's guess until then).
func rate_of(res: String) -> float:
	return float(rate.get(res, S["work"]["rates"].get(res, 10.0)))

## Booked by the sim where gathered goods reach the stores (and fields add food).
func note_yield(res: String, amt: float) -> void:
	if amt > 0.0: _yield[res] = float(_yield.get(res, 0.0)) + amt

## HUD-only time accounting: work is counted while someone has a priced work job, and
## walking only while they travel to or from that work. These counters do not affect choices.
func note_work_time(u: E.Unit, dt: float) -> void:
	if u.role == "child" or u.dead: return
	var j: Dictionary = u.job if choice_of(u.job) != "" else u.resume_job
	if choice_of(j) != "": _cache_work_secs += dt

func note_walk_time(u: E.Unit, dt: float) -> void:
	if u.role == "child" or u.dead: return
	var j: Dictionary = u.job if choice_of(u.job) != "" else u.resume_job
	if choice_of(j) != "": _cache_walk_secs += dt

func walk_share() -> float:
	if _cache_work_secs > 0.0: return clampf(_cache_walk_secs / _cache_work_secs, 0.0, 1.0)
	return float(_cache_trend[-1].get("walk", -1.0)) if not _cache_trend.is_empty() else -1.0

## Recent daily coverage, work values and walk shares for the Society panel (bounded HUD history).
func trend_summary() -> Array:
	return _cache_trend.duplicate(true)

func _record_trend() -> void:
	var day: int = sim.day()
	if day == _cache_trend_day: return
	_cache_trend_day = day
	var coverage := {}
	var short := shortfalls()
	for need in short: coverage[need] = clampf(1.0 - float(short[need]), 0.0, 1.0)
	_cache_trend.append({"day": day, "coverage": coverage, "prices": market.duplicate(), "weights": last.duplicate(), "walk": walk_share()})
	while _cache_trend.size() > int(S.get("trend_days", 90)):
		_cache_trend.pop_front()
	_cache_work_secs = 0.0
	_cache_walk_secs = 0.0

## The model's level for the tribe now: the village's level on the one ladder (society.json
## levels, sim.tier_of(); vision_plan 0.4). The Steward's round asks for it for every hand
## placed, so it is kept for the tick (a town's tier_of() walks the village's buildings).
var _cache_level := ""
var _cache_level_t := -1.0
func level() -> String:
	if sim.in_tick() and _cache_level_t == sim.time: return _cache_level
	var lv: String = sim.tier_of(D.VILLAGE)
	_cache_level = lv
	_cache_level_t = sim.time if sim.in_tick() else -1.0
	return lv

## The resource a job brings in ("" for none): gathering its res, a field its crop (food).
static func job_res(j: Dictionary) -> String:
	match j.get("type", ""):
		"gather": return str(j.get("res", ""))
		"field": return str(j.get("crop", "food"))
	return ""

## Hands on each choice now: gathering by resource, fields as food, crafts, rites, building.
## Asked for a few times a tick, and it must be fresh each time: the Steward hands out work
## as it goes, so who is at what changes within the tick.
func hands_now() -> Dictionary:
	if not sim.in_tick(): return _hands_now()
	_people_counts()
	if _cache_memo_check: _memo_checked(_cache_hcount == _hands_now())
	return _cache_hcount.duplicate() # (the callers add to it)

## Who is at what, kept up to date (a town makes several decisions a tick, and counting
## everyone for each made them O(people²)): counted afresh once, and after that only the
## people whose job or role changed since are counted again (E.Unit.dirty: a job or role replaced, sim.jobs_changed(u) for an edit in place).
## Counted afresh too when what can't mark a person changes: someone dies or is born
## (the living), a node or a building goes or comes, or a food node changes its kind in place
## (E.ResNode.food_rev): a food work's kind is read through them.
## Exact: the same counts as afresh (test_people_memo checks every answer against it).
## _cache_rec: id -> [the person, their choice ("" none), their food kind ("" none)].
var _cache_rec := {}
var _cache_hcount := {} # choice -> hands
var _cache_fcount := {} # food kind -> hands (the persistence forecast, food_forecast())
var _cache_pkey: Array = []
var _cache_pnodes: Array = []
func _people_counts() -> void:
	var key := [sim.units.size(), sim._cache_gone, sim.nodes.size(), sim.next_id, sim._cache_structs_n, E.ResNode.food_rev] # (next_id: a node gone and another made in one tick leave the size as it was)
	if key != _cache_pkey or not is_same(sim.nodes, _cache_pnodes) or E.Unit.overflow:
		_cache_pkey = key
		_cache_pnodes = sim.nodes
		E.Unit.dirty.clear()
		E.Unit.overflow = false
		_cache_rec = {}
		_cache_hcount = {}
		_cache_fcount = {}
		for u in sim.living():
			var r := _rec_of(u)
			_cache_rec[u.id] = r
			_count(r, 1)
		return
	for u in E.Unit.dirty:
		var old = _cache_rec.get(u.id)
		if old == null or not is_same(old[0], u): continue # (someone of another world, or not among the living counted)
		_count(old, -1)
		var r := _rec_of(u)
		_cache_rec[u.id] = r
		_count(r, 1)
	E.Unit.dirty.clear()

func _rec_of(u: E.Unit) -> Array:
	if u.dead or u.role == "child" or u.job.get("leisure", false): return [u, "", ""] # (pastimes are free time, not hands on a need)
	return [u, choice_of(u.job), food_kind(u.job) if job_res(u.job) == "food" else ""]

func _count(r: Array, d: int) -> void:
	for at in [[_cache_hcount, r[1]], [_cache_fcount, r[2]]]:
		var k: String = at[1]
		if k == "": continue
		var m: Dictionary = at[0]
		var v := int(m.get(k, 0)) + d
		if v == 0: m.erase(k)
		else: m[k] = v

## Tests: every count kept is checked against counting afresh (test_people_memo).
var _cache_memo_check := false
var _cache_memo_hits := 0
var _cache_memo_wrong := 0
func _memo_checked(same: bool) -> void:
	_cache_memo_hits += 1
	if not same: _cache_memo_wrong += 1

func _hands_now() -> Dictionary:
	var out := {}
	for u in sim.living():
		if u.role == "child": continue
		if u.job.get("leisure", false): continue # (pastimes are free time, not hands on a need)
		var c := choice_of(u.job)
		if c != "": out[c] = int(out.get(c, 0)) + 1
	return out

static func choice_of(j: Dictionary) -> String:
	match j.get("type", ""):
		"gather", "field": return job_res(j)
		"craft": return str(j.get("good", ""))
		"heal": return "heal"
		"keep_order": return "order"
		"train": return "train"
		"cook": return "cook"
		"art": return "art"
		"ritual": return "rites"
		"build": return "build"
		"explore": return "explore"
	return ""

## Measure the rates: what came in against the hand-seconds spent, folded into a running mean.
func measure(hands: Dictionary, dt: float) -> void:
	for c in hands:
		if c in ["art", "rites", "build", "food", "explore"]: continue
		_hand_s[c] = float(_hand_s.get(c, 0.0)) + float(hands[c]) * dt
	# food's hand-seconds weighed by what each hand's work yields now (a field in winter: 0), so the
	# rate is a hand's day at a season's yield of 1: winter can't teach that food work is worthless
	for u in sim.living():
		if u.role == "child" or u.job.get("leisure", false) or job_res(u.job) != "food": continue
		var fk := food_kind(u.job)
		_hand_s["food"] = float(_hand_s.get("food", 0.0)) + food_factor_now(fk) * dt
		_risk_s["food:" + fk] = float(_risk_s.get("food:" + fk, 0.0)) + dt
	if bool(S["work"]["trip"]["on"]): # (the trip of each at a walked work, as they would reckon it now: the mean their rate was measured over)
		for u in sim.living():
			if u.role == "child" or u.job.get("leisure", false): continue
			var c := choice_of(u.job)
			if not (c in S["work"]["trip"]["per_load"] or c in S["work"]["trip"]["per_stint"]): continue
			var t := trip_time(u, c)
			if t.is_empty(): continue
			var acc: Array = _trip_s.get(c, [0.0, 0.0])
			acc[0] = float(acc[0]) + float(t[0]) * dt
			acc[1] = float(acc[1]) + dt
			_trip_s[c] = acc
	for c in hands: # (every choice's time, for its risk: food's by the kind of food work, below)
		if c != "food": _risk_s[c] = float(_risk_s.get(c, 0.0)) + float(hands[c]) * dt
	_measure_t += dt
	if _measure_t < float(S["work"]["measure_every"]): return
	_measure_risk()
	var k := float(S["work"]["measure_k"])
	for res in D.RESOURCES: # (what came in a day, all sources, against the time measured)
		var got := float(_yield.get(res, 0.0)) / _measure_t * D.DAY_LEN
		income[res] = lerpf(float(income.get(res, got)), got, k)
	_measure_t = 0.0
	var prior: Dictionary = S["work"]["rates"]
	for res in prior:
		var hs := float(_hand_s.get(res, 0.0))
		var guess := float(prior[res])
		if hs < 30.0: # (too few hand-seconds to say: drift back toward the guess, so a rate nobody measures can't stay at nothing)
			if rate.has(res): rate[res] = lerpf(float(rate[res]), guess, k * 0.5)
			continue
		var per_day: float = float(_yield.get(res, 0.0)) / hs * float(S["work"]["job_secs"])
		rate[res] = maxf(guess * float(S["work"]["rate_floor"]), lerpf(rate_of(res), per_day, k)) # (and never below a share of it: a bad season can't shut a kind of work for good)
	for c in _trip_s:
		var acc: Array = _trip_s[c]
		if float(acc[1]) > 0.0: trip_avg[c] = lerpf(float(trip_avg.get(c, float(acc[0]) / float(acc[1]))), float(acc[0]) / float(acc[1]), k)
	_trip_s.clear()
	_hand_s.clear()
	_yield.clear()

## Fold the harm done at each choice into its measured risk: the share of a life a full-time
## hand loses at it a day (a running mean of weight measure_k; a choice too little worked to
## say drifts back toward none, as memory of a danger fades).
func _measure_risk() -> void:
	var k := float(S["work"]["measure_k"])
	var cs: Array = risk.keys()
	for c in _risk_s:
		if not c in cs: cs.append(c)
	for c in cs:
		var hs := float(_risk_s.get(c, 0.0))
		if hs < 30.0:
			risk[c] = lerpf(float(risk.get(c, 0.0)), 0.0, k * 0.5)
		else:
			risk[c] = lerpf(float(risk.get(c, 0.0)), float(_hurt.get(c, 0.0)) / hs * float(S["work"]["job_secs"]), k)
		if float(risk[c]) < 1e-5: risk.erase(c)
	_risk_s.clear()
	_hurt.clear()

## Harm done to u (sim.hurt_unit, before it is taken): booked against the work they were at,
## or had set aside to flee or fight, as a share of their life.
func note_hurt(u: E.Unit, dmg: float) -> void:
	if u.role == "child" or u.max_hp <= 0.0: return
	var j: Dictionary = u.job if choice_of(u.job) != "" else u.resume_job
	var c := choice_of(j)
	if c == "": return
	if c == "food": c = "food:" + food_kind(j) # (food's risk by kind: the hunt is not the berry bush)
	_hurt[c] = float(_hurt.get(c, 0.0)) + clampf(dmg, 0.0, maxf(u.hp, 0.0)) / u.max_hp

## What choice c costs u in risk, in the prices' units: its measured risk times what a life is
## worth to them (households.risk: `life`, leaned by their traits). Food's is the risk of the
## kind of food work a new hand would go to (new_food_kind, from the last weights()).
func risk_cost(u: E.Unit, c: String) -> float:
	var r := float(risk.get("food:" + new_food_kind if c == "food" else c, 0.0)) # (a food hand goes to the best food work to be had: its risk)
	if r <= 0.0: return 0.0
	var rc: Dictionary = S["households"]["risk"]
	var lean := 1.0
	for t in u.traits: lean *= float(rc["traits"].get(t, 1.0))
	return r * float(rc["life"]) * lean

# ------------------------------------------------------------------ food's two windows
## Food the tribe eats a day now (from the meals' rule: hunger at rest, plus the walk's).
var _cache_demand := {} # season -> what the tribe eats a day in it, this tick
var _cache_demand_t := -1.0
func food_demand(si: int) -> float:
	if sim.in_tick() and _cache_demand_t == sim.time and _cache_demand.has(si): return _cache_demand[si]
	if _cache_demand_t != sim.time:
		_cache_demand = {}
		_cache_demand_t = sim.time if sim.in_tick() else -1.0
	var sv: Dictionary = sim.RULES["survival"]
	var fill: float = float(sv["meal_fill"]) + sim.inv.add("meal")
	var mouths := 0.0
	for u in sim.living(): mouths += float(sv["child_hunger"]) if u.role == "child" else 1.0
	var hunger := float(sv["hunger_rate"]) * D.DAY_LEN * float(sim.hz.C["seasons"]["hunger"][si])
	var d := mouths * hunger * float(sv["meal"]) / fill * float(S["work"]["walk_food"])
	if sim.in_tick(): _cache_demand[si] = d
	return d

## The horizon (model §4): days from today through the next winter, at most horizon_max.
func horizon() -> Array:
	var days_per: int = sim.hz.SEASON_DAYS
	var d0: int = sim.hz.day_index()
	var end := (int(d0 / (days_per * 4)) * 4 + 4) * days_per # (the next spring's first day)
	if d0 >= end: end += days_per * 4
	var n := clampi(end - d0, 1, int(S["horizon_max"]))
	var out: Array = []
	for j in n: out.append(int((d0 + j) / days_per) % 4)
	return out

## How much a food job yields in season si, by the game's own tables (events.json seasons:
## a field's or dock's `yields`, the bushes' `berries`; a find yields in winter only if it
## says so; half the herds leave for the winter). Field/dock: the structure type; gather: the
## node kind.
var _cache_factor := {} # kind -> [the season's factor] (the game's own tables: fixed while it runs)
func food_factor(kind: String, si: int) -> float:
	var arr: Array = _cache_factor.get(kind, [])
	if arr.is_empty():
		arr = [null, null, null, null]
		_cache_factor[kind] = arr
	if arr[si] == null: arr[si] = _food_factor(kind, si)
	return float(arr[si])
func _food_factor(kind: String, si: int) -> float:
	var sz: Dictionary = sim.hz.C["seasons"]
	if sz["yields"].has(kind): return float(sz["yields"][kind][si])
	if kind == "bush": return float(sz["berries"][si])
	if kind in ["deer", "carcass"]: return 0.5 if si == 3 else 1.0
	if D.FINDS.has(kind) and si == 3 and not D.FINDS[kind].get("winter", false): return 0.0
	return 1.0

## A food work's yield today: the game's live yield (weather and all: a blight stops the
## fields, a drought thins the berries) for a field, a dock or the bushes, else its season's.
func food_factor_now(kind: String) -> float:
	if sim.hz.C["seasons"]["yields"].has(kind) or kind in sim.WORKED_TYPES: return sim.hz.food_mult(kind)
	if kind == "bush": return sim.hz.berry_mult()
	return food_factor(kind, sim.hz.season_idx())

## Food security (model §10), 0..1: the look-ahead coverage (today's food hands held) from
## work.secure_from (0) to secure_to (1), a step when they are equal. Births and newcomers
## follow it: a tribe that won't carry its winter with a margin takes in no more mouths. The
## designer's knob between growth and the band's hunger trap (society.md 14.6, open #12).
## Looked at once a second.
var _cache_secure := 1.0
var _cache_secure_t := -10.0
func food_security() -> float:
	if sim.time - _cache_secure_t < 1.0 and sim.time >= _cache_secure_t: return _cache_secure
	_cache_secure_t = sim.time
	var seasons := horizon()
	var none: Array = []
	for j in seasons.size(): none.append(0.0)
	var stores := float(sim.stock["food"])
	var supply := food_forecast(seasons)
	var c := c_horizon(stores, supply, none, seasons)
	var secure := _security_fraction(c)
	if bool(S["work"].get("birth_projection", false)):
		var extra := projected_birth_demand(seasons, secure)
		c = c_horizon(stores, supply, none, seasons, extra)
	_cache_secure = _security_fraction(c) # (treatment projects births from baseline security once: no feedback loop)
	return _cache_secure

func _security_fraction(coverage: float) -> float:
	var lo := float(work_val("secure_from"))
	var hi := float(work_val("secure_to"))
	return (1.0 if coverage >= hi else 0.0) if hi <= lo else clampf((coverage - lo) / (hi - lo), 0.0, 1.0)

## Food demand added by expected births over the horizon. The estimate uses the existing
## security gate once, fixed grown count and mood, seasonal birth multipliers, and current
## bed room tapered by projected births. It books each birth's food cost on its day and the
## child's expected meals from birth (half a day on its birth day). No projected birth feeds
## back into the gate used to estimate later births.
func projected_birth_demand(seasons: Array, baseline_security: float) -> Array:
	var extra: Array = []
	for _si in seasons: extra.append(0.0)
	if baseline_security <= 0.0: return extra
	var cb: Dictionary = sim.RULES["births"]
	var alive: Array = sim.living()
	var cap: int = sim.pop_cap()
	if alive.size() >= cap or float(sim.stock["food"]) < float(sim.story.count(cb["min_food"])): return extra
	var grown := alive.filter(func(u): return u.role != "child").size()
	var rate := maxf(1.0, float(grown) / float(cb["per_lines"])) / float(cb["every"]) * baseline_security
	if sim.folk.mood < float(cb["low_mood"]): rate *= float(cb["low_mood_mult"])
	var sv: Dictionary = sim.RULES["survival"]
	var fill: float = float(sv["meal_fill"]) + sim.inv.add("meal")
	var per_child := 0.0
	var projected_pop := float(alive.size())
	var projected_births := 0.0
	for j in seasons.size():
		var season: int = seasons[j]
		var seasonal_rate := rate * float(cb["winter"]) if season == 3 else rate
		var daily: float = seasonal_rate * D.DAY_LEN * sim.crowd_taper(projected_pop / maxf(1.0, float(cap)))
		daily = minf(daily, maxf(0.0, float(cap) - projected_pop))
		per_child = float(sv["hunger_rate"]) * D.DAY_LEN * float(sim.hz.C["seasons"]["hunger"][season]) * float(sv["meal"]) / maxf(0.01, fill) * float(S["work"]["walk_food"]) * float(sv["child_hunger"])
		extra[j] = daily * float(cb["cost"]) + (projected_births + daily * 0.5) * per_child
		projected_births += daily
		projected_pop += daily
	return extra

## The food work a new hand would take today: a field or dock with a free place, else the
## wild food that yields most this season (food_factor), "" if nothing yields. The Steward
## sends them to it (sim.set_to_work), so the forecast and the placement agree.
func best_food_kind(si: int) -> String:
	var reach := float(sim.RULES["vice"]["steward"]["area_r"])
	var best := ""
	var bf := 0.05
	var now: bool = si == sim.hz.season_idx()
	for t in sim.WORKED_TYPES:
		var f := food_factor_now(t) if now else food_factor(t, si)
		if f > bf and sim.free_field(D.VILLAGE, reach, [t]) != null:
			bf = f
			best = t
	if best != "": return best
	for k in food_kinds_near():
		var f := food_factor_now(k) if now else food_factor(k, si)
		if f > bf:
			bf = f
			best = k
	return best

## The kinds of wild food there is to gather (once a tick: a deep forest has many nodes).
var _cache_kinds := []
var _cache_kinds_t := -1.0
func food_kinds_near() -> Array:
	if _cache_kinds_t == sim.time: return _cache_kinds
	var seen := {}
	for n in sim.nodes_of("food"):
		if n.amount >= 1.0 and not seen.has(n.kind) and (sim.knows_find(n.kind) or not D.FINDS.has(n.kind)): seen[n.kind] = true
	_cache_kinds = seen.keys()
	_cache_kinds_t = sim.time
	return _cache_kinds

## The wild food kinds worth sending a hand to today (those that yield this season).
func yielding_kinds(si: int) -> Array:
	return food_kinds_near().filter(func(k): return food_factor(k, si) > 0.05)

## The kind of food work a job is (food_factor's key): the field's type, the node's kind.
func food_kind(j: Dictionary) -> String:
	if j.get("type", "") == "field":
		var s = sim.struct_by_id(int(j.get("struct_id", -1)))
		return s.type if s else "farm_plot"
	var n = sim.node_by_id(int(j.get("node_id", -1)))
	return n.kind if n else "bush"

## What food's today window asks for: today's eating `day_eat` and a reserve of it in store
## (M.reserve_days: two days for a band, less as the people grow, since many hands' intake
## varies less from day to day), but never more than the stores hold (sim.food_cap()): food
## past their room rots, so a target beyond it could never be met and would price food high
## every day however full the stores. The winter ahead is the look-ahead's (c_horizon).
func food_now_target(day_eat: float) -> float:
	var work := {"reserve_days": work_val("reserve_days"), "reserve_n": work_val("reserve_n")}
	return minf(day_eat * (1.0 + M.reserve_days(work, float(sim.living().size()))), float(sim.food_cap()))

## Food's look-ahead coverage: the stores carried day by day through the horizon (spoiling
## above the spoil-free reserve, the day's supply in, its eating out, and no more kept than the
## stores hold: sim.food_cap(), the rest rots), and the worst day's (what is left + demand so
## far) / demand so far: a shortfall carries on, a surplus past the stores' room does not.
## sup and add: food by day of the horizon (today's food hands held where they are; a new hand).
func c_horizon(stores: float, sup: Array, add: Array, seasons: Array, extra_need: Array = []) -> float:
	var keep := 1.0 - minf(0.9, sim.spoil_rate() * D.DAY_LEN)
	var safe := float(S["spoil_free"]["food"])
	var cap := float(sim.food_cap())
	var need := 0.0
	var worst := INF
	var b := stores
	for j in seasons.size():
		var dj := food_demand(seasons[j]) + (float(extra_need[j]) if j < extra_need.size() else 0.0)
		need += dj
		if b > safe: b = safe + (b - safe) * keep
		b = minf(cap, b + float(sup[j]) + float(add[j]) - dj)
		worst = minf(worst, (b + need) / maxf(1e-6, need))
	return worst

## The persistence forecast, by day of the horizon: every food hand now, held at their work,
## yielding what their work yields in each day's season against today's.
func food_forecast(seasons: Array) -> Array:
	var counts: Dictionary
	if sim.in_tick(): # (the hands by food kind, kept from change to change as hands_now())
		_people_counts()
		if _cache_memo_check: _memo_checked(_cache_fcount == _food_counts())
		counts = _cache_fcount
	else: counts = _food_counts()
	var sup: Array = []
	for j in seasons.size(): sup.append(0.0)
	var r := rate_of("food") # (a hand's day at a season's yield of 1)
	var kinds: Array = counts.keys()
	kinds.sort() # (summed in one order however the counts were made)
	for k in kinds:
		var f0 := food_factor_now(k)
		if f0 <= 0.05: continue
		var c := float(counts[k])
		for j in seasons.size(): sup[j] += r * (f0 if j == 0 else food_factor(k, seasons[j])) * c # (today at today's yield, weather and all; later days by their season)
	return sup

## The hands on food work by its kind (a field's or dock's building type, the node's kind),
## counted afresh: those food_forecast() holds at their work.
func _food_counts() -> Dictionary:
	var out := {}
	for u in sim.living():
		if u.role == "child" or u.job.get("leisure", false) or job_res(u.job) != "food": continue
		var k := food_kind(u.job)
		out[k] = int(out.get(k, 0)) + 1
	return out

# ------------------------------------------------------------------ the weights
## Every choice's weight for one more hand now (model §8). `site`: an unfinished site waits.
func weights(site: bool) -> Dictionary:
	if not sim._cache_parts_on: return _weights(site)
	var t0 := Time.get_ticks_usec()
	var out := _weights(site)
	sim.part("  of all: soc.weights (decide)", Time.get_ticks_usec() - t0)
	return out

func _weights(site: bool) -> Dictionary:
	var n: float = sim.living().size()
	var t0 := Time.get_ticks_usec() if sim._cache_parts_on else 0
	var hands := hands_now()
	if sim._cache_parts_on: sim.part("    of weights: hands_now", Time.get_ticks_usec() - t0)
	for c in placed: hands[c] = int(hands.get(c, 0)) + int(placed[c])
	var out := {}
	var sw: Dictionary = sim.RULES["vice"]["steward"]
	var pol: Dictionary = sw.get("policy", {}).get(sim.steward_policy, {})
	var targets: Dictionary = sim.steward_needs_targets()
	# food: now and the horizon
	var seasons := horizon()
	t0 = Time.get_ticks_usec() if sim._cache_parts_on else 0
	var sup := food_forecast(seasons) # (the hands on food now, held where they are: the persistence forecast)
	if sim._cache_parts_on: sim.part("    of weights: food_forecast", Time.get_ticks_usec() - t0)
	var placed_f := float(placed.get("food", 0))
	var day_eat := food_demand(seasons[0])
	var f_rate := rate_of("food") # (a hand's day at a season's yield of 1, measured)
	var new_kind := best_food_kind(seasons[0]) # (where a new food hand would go: the best food work to be had today)
	new_food_kind = new_kind
	var f0 := food_factor_now(new_kind) if new_kind != "" else 0.0
	var s_now := f_rate * f0 if f0 > 0.05 else 0.0 # (no delayed payoff: food work that yields nothing today gains nothing)
	var add: Array = []
	for j in seasons.size():
		var fj := f0 if j == 0 else (food_factor(new_kind, seasons[j]) if new_kind != "" else 0.0)
		add.append(f_rate * fj)
		sup[j] += placed_f * f_rate * fj # (the hands placed this round)
	var flow: float = sup[0]
	if s_now > 0.0:
		var stores: float = sim.stock["food"]
		var c_now := (stores + flow) / maxf(1e-6, food_now_target(day_eat)) # (today's eating, and a reserve in store: meals and births draw on the stores)
		var buf := float(work_val("food_buffer")) # (food security: births want stores in hand, model §10)
		var none: Array = []
		for j in seasons.size(): none.append(0.0)
		var ch := c_horizon(stores, sup, none, seasons) / buf
		var ch2 := c_horizon(stores, sup, add, seasons) / buf
		var imp: Dictionary = S["impact"]["food_horizon"]
		var v_h := float(S["values"]["growth"]) * float(imp.get("growth", 0.0)) + float(S["values"]["mortality"]) * float(imp.get("mortality", 0.0)) * pow(float(S["delta"]), seasons.size())
		var w := n * (value("food_now") * M.gain(c_now, s_now, day_eat) + v_h * (M.benefit(ch2) - M.benefit(ch)))
		# the granaries as the Steward's target too: a hand's share of filling them (rules.json needs.food)
		out["food"] = w * float(pol.get("food", 1.0))
	# the other stocks: covered by the stock plus the hands on them, against the target
	for res in S["work"]["stock_needs"]:
		if not targets.has(res): continue
		var t := float(targets[res])
		var have: float = float(sim.stock.get(res, 0.0)) + float(hands.get(res, 0)) * rate_of(res)
		var need: String = S["work"]["stock_needs"][res]
		out[res] = value(need) * n * M.gain(have / maxf(1e-6, t), rate_of(res), t) * float(pol.get(res, 1.0))
	# scouting: knowledge's hands per head (the level's), for the share of the land in reach not yet seen
	var ex := explored_coverage()
	if ex < 1.0:
		var ec: Dictionary = S["explore"]
		var de := float(S["levels"][level()]["hands"].get(str(ec["need"]), 0.0)) * n * (1.0 - ex)
		if de > 0.0: out["explore"] = value(str(ec["need"])) * n * M.gain(float(hands.get("explore", 0)) / de, 1.0, de)
	# goods that wear: what one more maker saves (after the others: it reads their weights)
	for g in GOODS:
		var gw := good_weight(g, out, hands)
		if gw > 0.0: out[g] = gw
	# materials: what the pieces they let the makers make are worth (fibre for cloth)
	for x in S["work"]["inputs"]["list"]:
		var iw := input_weight(str(x), out, hands)
		if iw > 0.0: out[str(x)] = iw
	# order: disputes and coordination over the keepers' span (the Steward keeps order too)
	var od := order_demand_hands()
	if od > 0.0:
		var keepers := float(hands.get("order", 0)) + _steward_keeps()
		out["order"] = value("order") * n * M.gain(keepers / od, 1.0, od)
	# safety: the hands to be ready for the band a clan could send (the trained stand by)
	var sc := safety_coverage()
	if sc < 1.0: # (training raises the tribe's standing strength: worth it only while it falls short of the band to be ready for)
		var trainees := float(hands.get("train", 0))
		var g := float(S["work"]["train"]["gain"])
		out["train"] = value("safety") * n * M.gain(sc * (1.0 + g * trainees), sc * g, 1.0)
	# the cookhouse: meals cooked for everyone go further (food's consumption channel)
	var cd := cook_need_hands()
	if cd > 0.0: out["cook"] = value("food_now") * n * M.gain(float(hands.get("cook", 0)) / cd, 1.0, cd) * (1.0 - float(S["work"]["cook"]["hunger"]))
	# health, a service: the sick over the patients a healer tends
	var sick := 0
	for u in sim.living():
		if u.sick > 0.0: sick += 1
	if sick > 0:
		var hd := float(sick) / float(S["work"]["heal"]["patients"])
		out["heal"] = value("health") * n * M.gain(float(hands.get("heal", 0)) / hd, 1.0, hd)
	# comfort: the daily goods in use against what the level wants (crafts make them)
	if sim.folk.mood > 0.0:
		var cw := comfort_want()
		var cm: Dictionary = S["comfort"]
		var dcm := float(S["work"]["job_secs"]) / float(cm["art_secs"]) * float(cm["per_piece"]) / maxf(1.0, cw)
		var art_coverage := comfort_coverage()
		if bool(S["work"].get("art_hand_control", false)):
			art_coverage = clampf(art_coverage + float(hands.get("art", 0)) * dcm, 0.0, 1.0)
		out["art"] = value("comfort") * n * M.gain(art_coverage, dcm, 1.0)
	# needs met by hands: rites (spirit), building (shelter)
	var lv: Dictionary = S["levels"][level()]["hands"]
	for c in S["work"]["hand_needs"]:
		if c == "build" and not site: continue
		var need: String = S["work"]["hand_needs"][c]
		var d := float(lv.get(need, 0.0)) * n
		if d <= 0.0: continue
		var on_it := maxf(float(avg_hands.get(c, 0.0)), float(hands.get(c, 0) - int(placed.get(c, 0)))) + float(placed.get(c, 0))
		out[c] = value(need) * n * M.gain(on_it / d, 1.0, d) * float(pol.get(c, 1.0))
	return out

## The share of the land within the level's reach of the village (society.json explore.reach)
## that the tribe has seen, 0..1 (1 with no fog). Kept a few seconds: it counts fog cells.
var _cache_explore_t := -100.0
var _cache_explore := 1.0
var _cache_explore_area := 0.0
## The land cells within reach, kept: the sweep is thousands of cells each asking D.is_water()
## (the river's distance, per cell), and the land only changes when the reach does (the level
## grows) or a bridge is built or pulled down — what changes every few seconds is which cells
## are explored, so only the flags are counted per refresh. The weights ask it every 5 s of
## game time; the sweep was milliseconds of it and the kept cells a fraction of one. (It was
## the first guess at a town's ~25 ms vice-round hitch — not the cause: that was the safety
## recompute's threat.force, docs/turn_model.md 1h.)
var _cache_land_cells: Array = [] # cell indices (j * fog_w + i) within reach, not water
var _cache_land_key: Array = [] # [the reach, D.BRIDGES.size()] when the cells were swept
func explored_coverage() -> float:
	if not sim.fog_enabled or sim.fog_w == 0: return 1.0
	if absf(sim.time - _cache_explore_t) < 5.0: return _cache_explore
	_cache_explore_t = sim.time
	var r := float(S["explore"]["reach"].get(level(), 1400.0))
	if not (_cache_land_key.size() == 2 and _cache_land_key[0] == r and _cache_land_key[1] == D.BRIDGES.size()):
		var c0: Vector2 = D.VILLAGE
		var cells: Array = []
		var i0 := clampi(int((c0.x - r) / D.FOG_CELL), 0, sim.fog_w - 1)
		var i1 := clampi(int((c0.x + r) / D.FOG_CELL), 0, sim.fog_w - 1)
		var j0 := clampi(int((c0.y - r) / D.FOG_CELL), 0, sim.fog_h - 1)
		var j1 := clampi(int((c0.y + r) / D.FOG_CELL), 0, sim.fog_h - 1)
		for j in range(j0, j1 + 1):
			for i in range(i0, i1 + 1):
				var c := Vector2((i + 0.5) * D.FOG_CELL, (j + 0.5) * D.FOG_CELL)
				if c.distance_squared_to(c0) > r * r or D.is_water(c): continue
				cells.append(j * sim.fog_w + i)
		_cache_land_cells = cells
		_cache_land_key = [r, D.BRIDGES.size()]
	var land := _cache_land_cells.size()
	var seen := 0
	for ci in _cache_land_cells:
		if sim.explored[ci] == 1: seen += 1
	_cache_explore = float(seen) / float(land) if land > 0 else 1.0
	_cache_explore_area = float(land) * D.FOG_CELL * D.FOG_CELL
	return _cache_explore

# ------------------------------------------------------------------ one rule for everyone
## The choice a person's trade works at ("" for a trade with no work of its own: herder,
## warrior, scout), from careers.json `work`.
func trade_choice(u: E.Unit) -> String:
	return career_choice(u.career)

## The choice a career works at, by its id ("" for none).
func career_choice(id: String) -> String:
	if id == "": return ""
	var w: Dictionary = sim.careers.def(id).get("work", {})
	if w.has("gather"): return str(w["gather"])
	if w.has("work_at"): return "food"
	if w.get("ritual", false): return "rites"
	if w.get("art", false): return "art"
	if w.get("build", false): return "build"
	if w.has("craft"): return str(w["craft"])
	if w.get("heal", false): return "heal"
	if w.get("cook", false): return "cook"
	return ""

## How productive u is at a choice: their skill on the one curve, and their trade's edge at
## their own trade (careers.json work_mult).
func productivity(u: E.Unit, choice: String) -> float:
	var skill: String = S["work"]["skills"].get(choice, "forage")
	var p: float = sim.skill_mult(u.lv(skill))
	if choice == trade_choice(u) and sim.careers.on: p *= float(sim.careers.C["work_mult"])
	return p * trip_share(u, choice)

## What u's walk to a choice does to their hand's worth there (work.trip, docs/simulation.md
## §9.3), a multiplier on their productivity. Time: the share of a trip spent at the work, W /
## (W + the walk there and back), against the mean share of those at it now (trip_avg): the
## measured rate (rate_of) already holds the tribe's mean walk, so a nearer place than theirs
## pays more and a farther one less. Food: the food the walk burns, as the time to gather it
## again, is in no measured rate, so it counts whole. Gathering walks once a load (to the nearest
## place it yields, from round their home); a field and a building site once a stint; work at
## home or in the village walks nothing (1). 0 when nothing of it is within the Steward's reach.
func trip_share(u: E.Unit, choice: String) -> float:
	var tc: Dictionary = S["work"]["trip"]
	if not bool(tc["on"]): return 1.0
	if not (choice in tc["per_load"] or choice in tc["per_stint"]): return 1.0
	var t := trip_time(u, choice)
	if t.is_empty(): return 0.0
	var avg := float(trip_avg.get(choice, 0.0))
	var rel: float = clampf(float(t[0]) / avg, 0.0, float(tc["max_rel"])) if avg > 0.0 else 1.0
	return rel * float(t[1])

## The best place for a choice near u, as [the share of a trip's time spent at the work, the
## share of what is left once the food the walk burns is gathered again]; [] when there is none.
func trip_time(u: E.Unit, choice: String) -> Array:
	var spot := trip_spot(u, choice)
	if spot.is_empty(): return []
	var sv: Dictionary = sim.RULES["survival"]
	var per_food := float(S["work"]["job_secs"]) / maxf(0.001, rate_of("food")) # (seconds to gather a food)
	var best: Array = []
	for opt in spot: # ([distance, work seconds at rate 1, at a field or site: true])
		var d := float(opt[0])
		var work: float = float(opt[1])
		if not bool(opt[2]): work = float(sim.carry_cap(u)) / maxf(0.01, work * float(work_val("gather").get(choice, 1.0)) * sim.skill_mult(u.lv("forage"))) # (a load's collecting)
		var walk := 2.0 * d / maxf(1.0, sim.walk_speed(u))
		var burnt := d * (float(S["work"]["trip"]["loaded"]) + 1.0) * float(sv["walk_hunger"]) * float(sv["meal"]) / float(sv["meal_fill"]) # (food: hunger walked off, at a meal's fill; a load home is heavier)
		var row := [work / (work + walk), (work + walk) / (work + walk + burnt * per_food)]
		if best.is_empty() or float(row[0]) * float(row[1]) > float(best[0]) * float(best[1]): best = row
	return best

## The places a choice's work is done near u's home, as [[distance, work seconds, stint?]]:
## a free field and the nearest wild food yielding now (food), the nearest node (other
## gathering), the site waiting for builders (build). [] when none is within reach. Kept for
## the tick per cell of the land (work.trip cell): a town asks once per corner, not per head.
var _cache_trip := {}
var _cache_trip_t := -1.0
func trip_spot(u: E.Unit, choice: String) -> Array:
	var tc: Dictionary = S["work"]["trip"]
	var at: Vector2 = sim.home_spot(u)
	if not (sim.in_tick() and _cache_trip_t == sim.time):
		_cache_trip = {}
		_cache_trip_t = sim.time if sim.in_tick() else -1.0
	var cell := float(tc["cell"])
	var key := "%d:%d:%s" % [int(floor(at.x / cell)), int(floor(at.y / cell)), choice]
	if _cache_trip.has(key): return _cache_trip[key]
	var reach := float(sim.RULES["vice"]["steward"]["area_r"])
	var sh: Array = sim.RULES["vice"]["steward"]["shift"]
	var stint := (float(sh[0]) + float(sh[1])) * 0.5
	var out: Array = []
	if choice == "build":
		var site = sim.site_for(u)
		if site != null: out.append([at.distance_to(site.pos), stint, true])
	elif not choice in tc["per_load"]: # (a crop of the fields: flax)
		var crop_field = sim.free_field(at, reach, sim.crop_types(choice))
		if crop_field != null: out.append([at.distance_to(crop_field.pos), stint, true])
	else:
		var kinds: Array = []
		if choice == "food":
			var field = sim.free_field(at, reach)
			if field != null: out.append([at.distance_to(field.pos), stint, true])
			kinds = yielding_kinds(sim.hz.season_idx())
		if choice != "food" or not kinds.is_empty():
			var n = sim.find_node(choice, at, D.region_at(at), reach, kinds)
			if n != null: out.append([at.distance_to(n.pos), float(D.node_kind(n.kind, "rate")) if not D.FINDS.has(n.kind) else float(D.FINDS[n.kind].get("rate", 1.0)), false])
	_cache_trip[key] = out
	return out

## The one rule (model §8, the invisible hand): every person works where their hand is worth
## most, the work's price (its weight: what one more hand gains the tribe) times their own
## productivity at it. A good in plenty is worth nothing, so even its masters turn to what is
## wanted; a specialist keeps to their trade while it pays them at least as well as anything
## else (comparative advantage). Returns [choice, value]; "" when nothing is worth a hand.
func best_for(u: E.Unit, w: Dictionary) -> Array:
	var best := ""
	var bw := float(S["work"]["min_weight"])
	for c in w:
		if c == "art" and not sim.folk.can_art(u): continue
		if c == "heal" and u.lv("lore") < int(sim.hz.C["sickness"]["recover"]["healer_lore"]): continue # (only those who know the healing)
		var v := float(w[c]) * productivity(u, c)
		if v > bw:
			bw = v
			best = c
	return [best, bw]

## What u likes doing, per choice, as a share of their best work's worth (households.md, model
## §15.3): the trades they have a calling for, their traits' leanings, friends and kin at the
## same work. Small next to the prices: it shapes ties and near-ties, not famines.
func taste(u: E.Unit) -> Dictionary:
	var t: Dictionary = S["households"]["taste"]
	var out := {}
	if not u.calling.is_empty(): # (the callings, against their strongest)
		var top := 0.0
		for id in u.calling: top = maxf(top, float(u.calling[id]))
		if top > 0.0:
			for id in u.calling:
				var c := career_choice(id)
				if c != "": out[c] = float(out.get(c, 0.0)) + float(t["calling"]) * float(u.calling[id]) / top
	for tr_id in u.traits:
		var lean: Dictionary = t["traits"].get(tr_id, {})
		for c in lean: out[c] = float(out.get(c, 0.0)) + float(lean[c])
	var friend_at := float(sim.life.C["bonds"]["friend_at"]) if sim.life.C.has("bonds") else 30.0
	var company := {}
	for id in u.bonds: # (friends and kin at a work draw one to it: work is company, up to company_max)
		var o = sim.unit_by_id(int(id))
		if o == null or o.dead: continue
		var kin: bool = o.parent_id == u.id or u.parent_id == o.id
		if not kin and float(u.bonds[id]) < friend_at: continue
		var c := choice_of(o.job)
		if c != "": company[c] = float(company.get(c, 0.0)) + float(t["kin"] if kin else t["friends"])
	for c in company: out[c] = float(out.get(c, 0.0)) + minf(float(company[c]), float(t["company_max"]))
	if u.fatigue > 0.0: # (the weary lean away from heavy work)
		for c in t["heavy"]: out[c] = float(out.get(c, 0.0)) - float(t["fatigue"]) * u.fatigue / 100.0
	return out

# ------------------------------------------------------------------ households, stage 2 (§15.2-§15.3)
## The share of their work's worth a household keeps now: by level, moved by the tribute policy.
func keep_now() -> float:
	return clampf(float(S["households"]["keep"].get(level(), 0.0)) * sim.inv.mul("keep"), 0.0, 1.0)

## The tribe's care for the commons now: high in a band, falling past a face-to-face size (n0),
## raised by order's coverage (watched work). Without anyone's traits.
func civic_now() -> float:
	var cv: Dictionary = S["households"]["civic"]
	var n := float(sim.living().size())
	var base := float(cv["band"]) / (1.0 + pow(n / float(cv["n0"]), float(cv["k"])))
	return clampf(base + float(cv["order"]) * order_coverage() * (1.0 - base), 0.0, 1.0)

## u's own care for the commons: the tribe's, leaned by their traits.
func civic_of(u: E.Unit) -> float:
	var c := civic_now()
	var lean: Dictionary = S["households"]["civic"]["traits"]
	for t in u.traits: c += float(lean.get(t, 0.0))
	return clampf(c, 0.0, 1.0)

## How much of a priced work's worth counts for u: what they keep, and what they care that it
## earns everyone (§15.3: the same for every priced choice, so it never reorders them; it
## weighs them against taste, risk and rest).
func earn_factor(u: E.Unit) -> float:
	var k := keep_now()
	return k + (1.0 - k) * civic_of(u)

## Whether the Steward places u (a share civic_now() of the idle, each by a fixed hash of
## their id); the rest choose their own work (self_work).
func steward_places(u: E.Unit) -> bool:
	return fposmod(float(u.id) * 0.6180339887, 1.0) < civic_now()

## What a full-time hand's day at choice c brings in, at the trade prices (price_of): a
## gatherer's at its measured rate, a maker's goods, and any other work (the rites, building,
## healing, order...) the tribe's output per grown-up a day. Times their productivity.
func work_value(u: E.Unit, c: String) -> float:
	var v: float
	if GOODS.has(c): v = float(S["work"]["job_secs"]) / float(GOODS[c]["work"]) * price_of(c)
	elif S["work"]["rates"].has(c) and not c in ["tools", "cloth", "pots"]: v = rate_of(c) * price_of(c)
	else: v = wage()
	return v * productivity(u, c)

## The tribe's output per grown-up a day, at the trade prices: what any work is worth that
## brings in no goods of its own.
func wage() -> float:
	return output_per_head() * float(sim.living().size()) / maxf(1.0, float(_grown_ups()))

## Book a round's work into the purses (§15.2): each grown-up at a work earns what it brings
## in (work_value), a full-time hand's day per job_secs; they keep keep_now() of it and the
## rest is tribute to the public purse.
func _pay(dt: float) -> void:
	var k := keep_now()
	var per := dt / float(S["work"]["job_secs"])
	for u in sim.living():
		if u.role == "child" or u.job.get("leisure", false): continue
		var c := choice_of(u.job)
		if c == "": continue
		var earned := work_value(u, c) * per
		if earned <= 0.0: continue
		var f = sim.fam.of(u)
		f.purse += earned * k
		sim.fam.note_brought(f, u, earned * k)
		public_purse += earned * (1.0 - k)

# ------------------------------------------------------------------ households, stage 3: what purses buy (§15.4)
## Brewing (§15.4): each tavern, while the food security is at its `secure`, turns `food` a day
## into `goods` a day; its household buys the food from the commons (the public purse) and
## sells the goods, keeping their worth.
func _brew(dt: float) -> void:
	for t in S["households"]["private"]["ventures"]["types"]:
		var bw: Dictionary = D.STRUCTURES.get(t, {}).get("brew", {})
		if bw.is_empty(): continue
		for s in sim.built_of(t):
			if not sim.ours(s) or food_security() < float(bw["secure"]): continue
			var f := float(bw["food"]) * dt / D.DAY_LEN
			if float(sim.stock["food"]) < f: continue
			sim.stock["food"] -= f
			sim.note_food("out", "brewed", f)
			var g := str(S["comfort"]["good"])
			var made: float = float(bw["goods"]) * sim.inv.mul("venture") * dt / D.DAY_LEN # (money and markets: a venture sells, so makes, more)
			sim.stock[g] = float(sim.stock.get(g, 0.0)) + made
			note_yield(g, made)
			var owner = owner_of(s)
			if owner != null:
				owner.purse += made * price_of(g) - f * price_of("food")
				public_purse += f * price_of("food")
				sim.mkt.note(made * price_of(g), g, made) # (the drink sold over the tavern's boards)

## Worth changing hands teaches trading (phase 2: money and markets are found by the trade
## the households already do): `value` paid by u, at methods.trade_practice a unit of worth.
func note_trade(u: E.Unit, value: float) -> void:
	if value > 0.0: sim.evo.practice(u, "trade", value * float(S["methods"]["trade_practice"]))

## What a venture of type t would bring its household a day now (§15.4): a tavern its
## brewing's margin while food is plentiful; a workshop its fee on the makers at its good
## (those at the work now, up to its hands), less what its own household would make anyway.
func venture_income(t: String) -> float:
	var sd: Dictionary = D.STRUCTURES[t]
	if sd.has("brew"):
		var bw: Dictionary = sd["brew"]
		if food_security() < float(bw["secure"]): return 0.0
		return float(bw["goods"]) * sim.inv.mul("venture") * price_of(str(S["comfort"]["good"])) - float(bw["food"]) * price_of("food")
	if sd.has("workshop"):
		var ws: Dictionary = sd["workshop"]
		var g := str(ws["good"])
		if not GOODS.has(g): return 0.0
		var makers := minf(minf(float(hands_now().get(g, 0)), float(ws["hands"])), shop_supplied(t))
		var pieces: float = float(S["work"]["job_secs"]) / float(GOODS[g]["work"]) * float(ws["mult"]) * sim.inv.mul("venture")
		return makers * pieces * float(ws["fee"]) * price_of(g)
	return 0.0

## How many makers the material of workshop type t keeps at work (recipe(): its input, else
## the good's cost): what comes in a day (income, measured) and the store spread over the
## venture's payback days, against what a maker uses there a day. INF for a workshop of no material.
func shop_supplied(t: String) -> float:
	var ws: Dictionary = D.STRUCTURES[t]["workshop"]
	var g := str(ws["good"])
	var inp: Dictionary = ws.get("input", GOODS[g]["cost"])
	var pieces: float = float(S["work"]["job_secs"]) / float(GOODS[g]["work"]) * float(ws["mult"]) * sim.inv.mul("venture")
	var days := float(S["households"]["private"]["ventures"]["payback_days"])
	var out := INF
	for x in inp:
		var per := float(inp[x]) * pieces
		if per <= 0.0: continue
		out = minf(out, (float(income.get(x, 0.0)) + float(sim.stock.get(x, 0.0)) / days) / per)
	return out

## How many of venture t the tribe has room for: a tavern one per per_people people, a
## workshop one per its `hands` makers at its good.
func venture_room(t: String) -> int:
	var sd: Dictionary = D.STRUCTURES[t]
	var vc: Dictionary = S["households"]["private"]["ventures"]
	if sd.has("workshop"): return int(minf(float(hands_now().get(str(sd["workshop"]["good"]), 0)), shop_supplied(t)) / float(sd["workshop"]["hands"]))
	var per := float(vc["per_people"].get(t, 0.0))
	return int(float(sim.living().size()) / per) if per > 0.0 else 0

## A household raises a building that pays it (§15.4, households.private.ventures): the first
## venture that has room, can be built, and pays back its cost within payback_days, by the
## richest household whose purse holds margin times the cost. One at a time. Returns who did.
var _venture_t := 0.0
func _ventures(dt: float) -> E.Unit:
	_venture_t += dt
	var pc: Dictionary = S["households"]["private"]
	if _venture_t < float(pc["every"]): return null
	_venture_t = 0.0
	if keep_now() <= 0.0 or sim.rest_time(): return null
	var vc: Dictionary = pc["ventures"]
	for t in vc["types"]:
		if not D.STRUCTURES.has(t) or sim.struct_block(t) != "": continue
		var have: int = sim.structures.filter(func(x): return x.type == t and sim.ours(x)).size()
		if have >= venture_room(t): continue
		var cost: Dictionary = sim.place_cost(t)
		var v := cost_value(cost)
		var inc := venture_income(t)
		if inc <= 0.0 or v / inc > float(vc["payback_days"]) or not sim.can_afford({"wood": cost["wood"], "stone": cost["stone"]}): continue
		var buyer: E.Unit = null
		for u in sim.living():
			if u.role == "child" or purse_of(u) < v * float(pc["margin"]): continue
			if buyer == null or purse_of(u) > purse_of(buyer) or (purse_of(u) == purse_of(buyer) and u.id < buyer.id): buyer = u
		if buyer == null: continue
		var p: Vector2 = sim.improve.spot(t, "village")
		if p == Vector2.INF: continue
		var site = sim.place_structure(t, p)
		if site == null: continue
		var bf = sim.fam.of(buyer)
		site.household = bf.id
		bf.purse -= v
		sim.add_log(sim.tr("%s's family raises a %s: it will pay them.") % [sim.tr(buyer.name), sim.tr(D.STRUCTURES[t]["name"])], "build", [buyer])
		return buyer
	return null

## The worth of a cost in materials, at the trade prices.
func cost_value(cost: Dictionary) -> float:
	var v := 0.0
	for r in cost:
		if r in D.RESOURCES: v += float(cost[r]) * price_of(r) # (materials only: a cost's "work" is the builders')
	return v

## Whether a building of this type is a home, owned by a household (households.private.types).
func is_private(type: String) -> bool:
	return type in S["households"]["private"]["types"]

## Whether a building of this type is a family's home: private, with beds, and not a venture.
func is_home(type: String) -> bool:
	return is_private(type) and int(D.STRUCTURES[type].get("cap", 0)) > 0 and not type in S["households"]["private"]["ventures"]["types"]

## How many live in each home (u.home_id), by its id.
func residents() -> Dictionary:
	var out := {}
	for u in sim.living():
		if u.home_id >= 0: out[u.home_id] = int(out.get(u.home_id, 0)) + 1
	return out

## Who pays for a home at s: the household that will live in it, the richest grown-up of its
## settlement crowded in a full home or without a bed of their own (null: none).
func home_buyer(s: E.Structure) -> E.Unit:
	var lives := residents()
	var at: Vector2 = sim.settlement_of(s.pos)
	var best: E.Unit = null
	for u in sim.people_of(at):
		if u.role == "child": continue
		var h = sim.struct_by_id(u.home_id) if u.home_id >= 0 else null
		var crowded: bool = h == null or (h == s) or int(lives.get(h.id, 0)) >= int(D.STRUCTURES[h.type].get("cap", 0))
		if not crowded: continue
		if best == null or purse_of(u) > purse_of(best) or (purse_of(u) == purse_of(best) and u.id < best.id): best = u
	return best

## Pay for a building raised or enlarged by the commons' planner (improve.gd): a home's buyer
## pays their share (what they keep) and owns it; the public purse pays the rest, and all of a
## public work. Returns who paid for it as a household, or null.
func fund_build(s: E.Structure, cost: Dictionary) -> E.Unit:
	var v := cost_value(cost)
	var buyer: E.Unit = null
	var share := 0.0
	if is_private(s.upgrade if s.upgrade != "" else s.type):
		buyer = home_buyer(s)
		share = v * keep_now()
		if buyer == null or share <= 0.0 or purse_of(buyer) < share:
			buyer = null
			share = 0.0
	if buyer:
		var bf = sim.fam.of(buyer)
		bf.purse -= share
		s.household = bf.id
	public_purse = maxf(0.0, public_purse - (v - share))
	return buyer

## A household whose home is full and whose purse holds margin times what enlarging it costs
## enlarges it by itself (§15.4: a better home, more room for the kin). The richest first, one
## at a time. Returns who did, or null.
var _own_t := 0.0
func household_builds(dt: float) -> E.Unit:
	_own_t += dt
	var pc: Dictionary = S["households"]["private"]
	if _own_t < float(pc["every"]): return null
	_own_t = 0.0
	if keep_now() <= 0.0 or sim.rest_time(): return null
	var lives := residents()
	var rich: Array = sim.living().filter(func(u): return u.role != "child" and u.home_id >= 0 and purse_of(u) > 0.0)
	var pk := {} # (each one's family purse, asked once for the sort)
	for u in rich: pk[u.id] = purse_of(u)
	rich.sort_custom(func(a, b): return float(pk[a.id]) > float(pk[b.id]) or (float(pk[a.id]) == float(pk[b.id]) and a.id < b.id))
	for u in rich:
		var h = sim.struct_by_id(u.home_id)
		if h == null or not sim.ours(h) or not h.built or h.reno or not is_private(h.type): continue
		if int(lives.get(h.id, 0)) < int(D.STRUCTURES[h.type].get("cap", 0)): continue # (room enough at home)
		for o in sim.upgrades_for(h):
			if o["why"] != "": continue
			var cost := {"wood": o["wood"], "stone": o["stone"]}
			var v := cost_value(cost)
			var f = sim.fam.of(u)
			if f.purse < v * float(pc["margin"]) or not sim.can_afford(cost): continue
			if sim.upgrade(h.id, o["to"]) != "": continue
			f.purse -= v
			h.household = f.id
			sim.add_log(sim.tr("%s's family enlarges their home into a %s.") % [sim.tr(u.name), sim.tr(D.STRUCTURES[o["to"]]["name"])], "build", [u])
			return u
	return null

## Homes are a family's at every level (households.private.claim): a home of ours nobody owns
## is held by the family that lives in it, and a building whose owner is dead passes on (see
## inherit()). Every claim.every s. Returns how many buildings changed hands.
var _claim_t := 0.0
func keep_homes(dt: float) -> int:
	var cc: Dictionary = S["households"]["private"].get("claim", {})
	_claim_t += dt
	if _claim_t < float(cc.get("every", 5)): return 0
	_claim_t = 0.0
	var n := 0
	var owns := {} # family id -> it owns a home (one home a family)
	for s in sim.our_built():
		if s.household >= 0 and is_home(s.type): owns[s.household] = true
	var lives := {} # home id -> who has it as their home, by id
	for u in sim.living():
		if u.home_id >= 0:
			if lives.has(u.home_id): lives[u.home_id].append(u)
			else: lives[u.home_id] = [u]
	for s in sim.our_built():
		if not is_private(s.type): continue
		var o = sim.fam.by_id(s.household) if s.household >= 0 else null
		if o != null and sim.fam.alive(o): continue
		if o != null: # (died out or gone: it passes on)
			if inherit(s, lives.get(s.id, []), owns) != null or s.household == -1: n += 1
		elif cc.get("on", true) and is_home(s.type): # (nobody's: the family that lives in it holds it)
			for u in lives.get(s.id, []):
				if u.role == "child" or owns.has(sim.fam.of(u).id): continue
				s.household = sim.fam.of(u).id
				owns[s.household] = true
				n += 1
				break
	return n

## A building whose family has ended goes to an heir (its last head's): of a home, their kin
## who live in it, else their kin whose family has no home of its own, else another family
## that lives there; of a venture, their kin. With no heir it is the commons' again
## (household -1). `lives`: who has it as their home; `owns`: the families that own a home
## already (by family id). Returns the heir (a person; their family owns it now), or null.
func inherit(s: E.Structure, lives: Array, owns: Dictionary) -> E.Unit:
	var o = sim.fam.head(sim.fam.by_id(s.household))
	var home: bool = is_home(s.type)
	var heir: E.Unit = null
	var kin: Array = sim.life.kin_of(o) if o != null else []
	kin = kin.filter(func(k): return k.role != "child" and not k.dead)
	kin.sort_custom(func(a, b): return a.id < b.id)
	if home:
		for k in kin:
			if k in lives:
				heir = k
				break
		if heir == null:
			for k in kin:
				if not owns.has(sim.fam.of(k).id):
					heir = k
					break
		if heir == null:
			for u in lives:
				if u.role != "child" and not owns.has(sim.fam.of(u).id):
					heir = u
					break
	elif not kin.is_empty(): heir = kin[0]
	var what: String = sim.tr(D.STRUCTURES[s.type]["name"]).to_lower()
	if heir != null:
		s.household = sim.fam.of(heir).id
		if home: owns[s.household] = true
		sim.add_log(sim.tr("%s's %s passes to %s.") % [sim.tr(o.name), what, sim.tr(heir.name)], "story", [heir])
	else:
		s.household = -1
		sim.add_log(sim.tr("%s's %s has no heir: it is the tribe's again.") % [sim.tr(o.name), what], "story", [])
	return heir

## The family that owns s (null: the commons', or a family that has ended).
func owner_of(s: E.Structure) -> E.Family:
	if s.household < 0: return null
	var f = sim.fam.by_id(s.household)
	return f if sim.fam.alive(f) else null

## Who speaks for the family that owns s (its head: their name and colour stand for it on
## screen), or null.
func owner_head(s: E.Structure) -> E.Unit:
	var f := owner_of(s)
	return sim.fam.head(f) if f != null else null

## What u's family holds in its purse.
func purse_of(u: E.Unit) -> float:
	return sim.fam.of(u).purse

## The home u's family owns (null: none).
func home_owned(u: E.Unit) -> E.Structure:
	var fid: int = sim.fam.of(u).id
	for t in S["households"]["private"]["types"]:
		if not is_home(t): continue
		for s in sim.built_of(t):
			if s.household == fid: return s
	return null

# ------------------------------------------------------------------ how buildings look (config/looks.json)
var LOOKS: Dictionary = preload("res://scripts/config.gd").load_cfg("looks")
var _cache_standing := {} # family id -> standing last shown (the hold margin needs the last one)
var _cache_mean_worth := [0.0, -10.0] # [mean, sim.time]

## What a household is worth: its purse and the goods it owns at today's prices.
func worth(f: E.Family) -> float:
	var v := maxf(0.0, f.purse)
	for g in f.goods: v += float(f.goods[g]) * price_of(str(g))
	return v

## The mean worth of the grown-ups, kept for a second (every home on screen asks for it).
func mean_worth() -> float:
	if sim.time - float(_cache_mean_worth[1]) < 1.0 and sim.time >= float(_cache_mean_worth[1]): return float(_cache_mean_worth[0])
	var tot := 0.0
	var n := 0
	for f in sim.fam.households():
		tot += worth(f)
		n += 1
	_cache_mean_worth = [tot / maxf(1.0, float(n)), sim.time]
	return float(_cache_mean_worth[0])

## A household's standing among the tribe's (config/looks.json standing): 0 poor, 1 middling,
## 2 well-off, by its worth against the mean; it changes only once it is `hold` past a line.
func standing(f: E.Family) -> int:
	var C: Dictionary = LOOKS["standing"]
	var mean := mean_worth()
	if mean < float(C["min_mean"]):
		_cache_standing.erase(f.id)
		return 1
	var k := worth(f) / mean
	var was: int = _cache_standing.get(f.id, 1)
	var hold := float(C["hold"])
	var poor := float(C["poor"]) * (1.0 + (hold if was == 0 else -hold))
	var rich := float(C["rich"]) * (1.0 + (-hold if was == 2 else hold))
	var now := 0 if k < poor else (2 if k > rich else 1)
	_cache_standing[f.id] = now
	return now

## The trade a household shows by its door (config/looks.json trades): its career's prop, else
## that of the calling it leans to most once that has calling_min points; "" for none.
func trade_shown(u: E.Unit) -> String:
	var T: Dictionary = LOOKS["trades"]
	var c := u.career
	if c == "":
		var ids: Array = u.calling.keys()
		ids.sort() # (a tie goes to the first id: the same look every frame)
		var best := float(T["calling_min"]) - 0.001
		for id in ids:
			if float(u.calling[id]) > best:
				best = float(u.calling[id])
				c = str(id)
	return str(T["careers"].get(c, ""))

## The commons' standing (config/looks.json civic): how well the tribe lives (standard(),
## 0..1), below `poor` run down (0), above `rich` grand (2), else kept (1); it changes only
## once it is `hold` past a line. The public works and the homes nobody owns show it.
var _cache_civic := 1
func civic_standing() -> int:
	var C: Dictionary = LOOKS["civic"]
	var v := standard()
	var hold := float(C["hold"])
	var poor := float(C["poor"]) + (hold if _cache_civic == 0 else -hold)
	var rich := float(C["rich"]) + (-hold if _cache_civic == 2 else hold)
	_cache_civic = 0 if v < poor else (2 if v > rich else 1)
	return _cache_civic

## How a building looks, for the renderer and a game master: its standing (0 poor or run
## down, 1 middling, 2 well-off or grand) and, for a home, the prop of its family's trade
## ("" none). A family's home or venture shows its owner's standing; the public works and
## the homes nobody owns, the commons' (civic_standing()); another clan's buildings are
## middling.
func building_look(s: E.Structure) -> Dictionary:
	if not sim.ours(s): return {"standing": 1, "trade": ""}
	var o := owner_of(s) if is_private(s.type) else null
	if o == null: return {"standing": civic_standing(), "trade": ""}
	return {"standing": standing(o), "trade": trade_shown(sim.fam.head(o)) if is_home(s.type) else ""}

## How many of our homes and other buildings show each standing (for a game master: who
## lives well, who poorly, and how the commons keep theirs).
func _standing_counts() -> Dictionary:
	var out := {"homes": {"poor": 0, "middling": 0, "well_off": 0}, "civic": ["run_down", "kept", "grand"][civic_standing()]}
	for t in S["households"]["private"]["types"]:
		if not is_home(t): continue
		for s in sim.built_of(t):
			out["homes"][["poor", "middling", "well_off"][int(building_look(s)["standing"])]] += 1
	return out

## The Gini of the purses and their mean, kept for a second (life asks for every person).
var _cache_spread := [0.0, 0.0]
var _cache_spread_t := -10.0
func _spread() -> Array:
	if sim.time - _cache_spread_t < 1.0 and sim.time >= _cache_spread_t: return _cache_spread
	_cache_spread_t = sim.time
	var tot := 0.0
	var n := 0
	for f in sim.fam.households():
		tot += maxf(0.0, f.purse)
		n += 1
	_cache_spread = [gini(), tot / maxf(1.0, float(n)), tot / maxf(1.0, float(_grown_ups()))]
	return _cache_spread

## What u's family holds per grown member (the share of the purse that is, in effect, theirs).
func purse_per_head(u: E.Unit) -> float:
	var f = sim.fam.of(u)
	return f.purse / float(_grown_in(f))

func _grown_in(f: E.Family) -> int:
	if f.members.size() <= 1: return 1
	var n := 0
	for m in sim.fam.living_members(f):
		if m.role != "child": n += 1
	return maxi(1, n)

# ------------------------------------------------------------------ methods found by necessity (phase 2)
## How short each need is now, 0 (covered) to 1 (not at all): 1 - B(coverage). Kept a second.
var _cache_short := {}
var _cache_short_t := -10.0
func shortfalls() -> Dictionary:
	if sim.time - _cache_short_t < 1.0 and sim.time >= _cache_short_t: return _cache_short
	_cache_short_t = sim.time
	var n: float = maxf(1.0, sim.living().size())
	var sick := 0.0
	for u in sim.living():
		if u.sick > 0.0: sick += 1.0
	var winter_ahead: bool = sim.hz.winter() or 3 in horizon()
	var cloth := coverage_of("cloth") if can_make("cloth") else 0.0
	var c := {"food": food_security(), "warmth": cloth if winter_ahead else 1.0,
		"shelter": float(sim.pop_cap()) / (n * float(S["build"]["shelter_margin"])), "health": 1.0 - sick / n,
		"safety": safety_coverage(), "order": order_coverage(), "spirit": spirit_coverage(), "comfort": comfort_coverage(),
		"labour": coverage_of("tools") if can_make("tools") else 0.0}
	_cache_short = {}
	for k in c: _cache_short[k] = 1.0 - M.benefit(clampf(float(c[k]), 0.0, 1.0))
	return _cache_short

## How much more practice toward method t teaches while the need it relaxes is short:
## 1 + methods.necessity x its shortfall (a hungry winter teaches storage, a crowded town law).
func necessity(t: Dictionary) -> float:
	var need := str(t.get("relaxes", ""))
	if need == "": return 1.0
	return 1.0 + float(S["methods"]["necessity"]) * float(shortfalls().get(need, 0.0))

# ------------------------------------------------------------------ households, stage 5: the consequences (§15.6)
## How far envy lowers u's spirits (consequences.envy.morale at the bottom): in proportion to
## how far their family's purse per grown member is below the tribe's per grown-up. Nothing
## while households keep nothing (a band).
func envy(u: E.Unit) -> float:
	if u.role == "child" or keep_now() <= 0.0: return 0.0
	var mean := float(_spread()[2])
	if mean <= 0.0: return 0.0
	return float(S["consequences"]["envy"]["morale"]) * clampf(1.0 - purse_per_head(u) / mean, 0.0, 1.0)

## The Gini's weight on what the tribe feels and needs: 0 while households keep nothing.
func spread_gini() -> float:
	return float(_spread()[0]) if keep_now() > 0.0 else 0.0

## Give `frac` of the commons' purse to the poorer half of the families, in equal shares (the
## story action share_out: the dispute's answer, a game master's verb).
func share_out(frac: float) -> void:
	var grown: Array = sim.fam.households()
	if grown.is_empty() or public_purse <= 0.0: return
	grown.sort_custom(func(a, b): return a.purse < b.purse or (a.purse == b.purse and a.id < b.id))
	var poor: Array = grown.slice(0, maxi(1, grown.size() / 2))
	var amt := public_purse * frac
	public_purse -= amt
	for f in poor: f.purse += amt / float(poor.size())
	_cache_spread_t = -10.0

var pending := "" # "dispute": the households grumble to the Council (sim._check_events)
var dispute_day := -100
var _dispute_t := 0.0
## The households grumble when the purses have grown far apart (consequences.dispute).
func _disputes(dt: float) -> void:
	_dispute_t += dt
	if _dispute_t < 5.0: return
	_dispute_t = 0.0
	var dc: Dictionary = S["consequences"]["dispute"]
	if pending != "" or sim.day() - dispute_day < int(dc["every_days"]) or sim.living().size() < int(dc["min_pop"]): return
	if spread_gini() < float(dc["gini"]): return
	dispute_day = sim.day()
	pending = "dispute"

## The dispute's vars: the Gini, the richest and the poorest families.
func dispute_vars() -> Dictionary:
	var grown: Array = sim.fam.households()
	grown.sort_custom(func(a, b): return a.purse > b.purse or (a.purse == b.purse and a.id < b.id))
	return {"gini": roundi(float(_spread()[0]) * 100.0), "rich": sim.tr(sim.fam.head(grown[0]).name) if not grown.is_empty() else "", "poor": sim.tr(sim.fam.head(grown[-1]).name) if not grown.is_empty() else ""}

var patrons := {} # apprentice id -> master id (patronage, consequences.patronage)
var _patron_t := 0.0
## Patronage (§15.6): a rich master takes the poorest grown-up without one as apprentice, pays
## them from their purse and teaches them their best skill; the two grow close. Pairs end when
## either is gone or the master can't pay.
func _patronage(dt: float) -> void:
	var pc: Dictionary = S["consequences"]["patronage"]
	for pid in patrons.keys(): # (each day's pay and teaching, spread over the step)
		var p = sim.unit_by_id(int(pid))
		var m = sim.unit_by_id(int(patrons[pid]))
		var pay := float(pc["pay"]) * dt / D.DAY_LEN
		if p == null or m == null or p.dead or m.dead or purse_of(m) < pay:
			patrons.erase(pid)
			continue
		sim.fam.of(m).purse -= pay
		sim.fam.of(p).purse += pay
		sim.fam.note_brought(sim.fam.of(p), p, pay)
		sim.gain_xp(p, _best_skill(m), float(pc["xp"]) * dt / D.DAY_LEN)
	_patron_t += dt
	if _patron_t < float(pc["every"]): return
	_patron_t = 0.0
	if keep_now() <= 0.0 or patrons.size() >= int(float(sim.living().size()) / float(pc["per_people"])): return
	var grown: Array = sim.living().filter(func(u): return u.role == "")
	var masters := {}
	for pid in patrons: masters[int(patrons[pid])] = true
	var rich: Array = grown.filter(func(u): return not masters.has(u.id) and not patrons.has(u.id) and purse_of(u) >= float(pc["pay"]) * float(pc["rich_days"]))
	if rich.is_empty(): return
	rich.sort_custom(func(a, b): return purse_of(a) > purse_of(b) or (purse_of(a) == purse_of(b) and a.id < b.id))
	var m = rich[0]
	var sk := _best_skill(m)
	var poor: Array = grown.filter(func(u): return u != m and u.family_id != m.family_id and not masters.has(u.id) and not patrons.has(u.id) and u.lv(sk) + int(pc["gap"]) <= m.lv(sk))
	if poor.is_empty(): return
	poor.sort_custom(func(a, b): return purse_of(a) < purse_of(b) or (purse_of(a) == purse_of(b) and a.id < b.id))
	var p = poor[0]
	patrons[p.id] = m.id
	if sim.life.on: sim.life.add_bond(m, p, float(pc["bond"]))
	sim.add_log(sim.tr("%s takes %s as an apprentice in %s, and pays the family's keep.") % [sim.tr(m.name), sim.tr(p.name), sim.tr(D.SKILL_NAMES[sk])], "folk", [m, p])

func _best_skill(u: E.Unit) -> String:
	var best := "craft"
	for k in D.SKILLS:
		if u.lv(k) > u.lv(best): best = k
	return best

## The spread of the purses, 0 (all alike) to 1 (one holds all): the Gini of the families'
## (the households with a grown member).
func gini() -> float:
	var xs: Array = []
	for f in sim.fam.households(): xs.append(maxf(0.0, f.purse))
	return gini_of(xs)

## The spread per head: each grown-up counted with their family's purse per grown member.
func gini_per_head() -> float:
	var xs: Array = []
	for f in sim.fam.households():
		var k := _grown_in(f)
		for i in k: xs.append(maxf(0.0, f.purse) / float(k))
	return gini_of(xs)

## The Gini of the numbers xs (0 for fewer than two).
func gini_of(xs: Array) -> float:
	var n := xs.size()
	if n < 2: return 0.0
	xs.sort()
	var tot := 0.0
	var cum := 0.0
	for i in n:
		tot += float(xs[i])
		cum += float(i + 1) * float(xs[i])
	if tot <= 0.0: return 0.0
	return (2.0 * cum) / (float(n) * tot) - (float(n) + 1.0) / float(n)

## The choice u makes for themselves (households, model §15.3): each choice's worth to them,
## the price times their productivity, normalised by their best (prices scale with the tribe,
## so a fixed temper would make a band choose at random and a city never), plus their taste,
## drawn softly: P ∝ exp((U / U* - 1) / temper). With temper 0 and no taste, best_for's pick.
## `skip`: choices already found impossible this time; `soft` false: their best, no draw.
## "" when nothing is worth a hand.
func choose_for(u: E.Unit, w: Dictionary, skip := {}, soft := true) -> String:
	var h: Dictionary = S["households"]
	var v := {}
	var top := 0.0
	for c in w:
		if skip.has(c): continue
		if c == "art" and not sim.folk.can_art(u): continue
		if c == "heal" and u.lv("lore") < int(sim.hz.C["sickness"]["recover"]["healer_lore"]): continue
		var x := float(w[c]) * productivity(u, c)
		if x <= float(S["work"]["min_weight"]): continue
		v[c] = x
		top = maxf(top, x)
	if v.is_empty(): return ""
	var temper := float(h["temper"])
	var ts: Dictionary = taste(u) if float(h["taste_scale"]) > 0.0 else {}
	var util := {}
	var best := ""
	var bu := -INF
	var f := earn_factor(u)
	var rest := float(h["leisure"])
	for c in v:
		var cost := risk_cost(u, c)
		if f * float(v[c]) <= cost: continue # (not worth the risk to them: better rest than go)
		var uc: float = (f * float(v[c]) - cost) / top + float(h["taste_scale"]) * float(ts.get(c, 0.0))
		if uc <= rest: continue # (worth no more than an idle hour)
		util[c] = uc
		if uc > bu or (uc == bu and c < best):
			bu = uc
			best = c
	if util.is_empty(): return ""
	if temper <= 0.0 or not soft: return best
	var keys: Array = util.keys()
	keys.sort() # (the same order every time: the same seed plays the same game)
	var total := 0.0
	var p := {}
	for c in keys:
		p[c] = exp((float(util[c]) - bu) / temper)
		total += float(p[c])
	var r := randf() * total
	for c in keys:
		r -= float(p[c])
		if r <= 0.0: return c
	return best

## The Steward's choice for u by the one rule ("" when nothing is worth a hand: rest),
## counted before the next hand is placed. `site`: an unfinished site waits for builders.
func pick(u: E.Unit, site: bool) -> String:
	var w := weights(site)
	last = w
	var best: String = choose_for(u, w)
	if best != "": placed[best] = int(placed.get(best, 0)) + 1
	return best

## Keep the actual comparison behind a society allocation for the person's sheet. The
## dictionary is plain saved state; values are the weights, productivity, taste and risk
## used at the moment the choice was made, not recomputed from today's prices.
func record_choice(u: E.Unit, w: Dictionary, winner: String, skip := {}) -> void:
	var ts := taste(u)
	var f := earn_factor(u)
	var top_value := 0.0
	for c in w:
		if skip.has(c) or float(w[c]) * productivity(u, c) <= float(S["work"]["min_weight"]): continue
		if c == "art" and not sim.folk.can_art(u): continue
		if c == "heal" and u.lv("lore") < int(sim.hz.C["sickness"]["recover"]["healer_lore"]): continue
		top_value = maxf(top_value, float(w[c]) * productivity(u, c))
	var rows: Array = []
	for c in w:
		if skip.has(c) or float(w[c]) * productivity(u, c) <= float(S["work"]["min_weight"]): continue
		if c == "art" and not sim.folk.can_art(u): continue
		if c == "heal" and u.lv("lore") < int(sim.hz.C["sickness"]["recover"]["healer_lore"]): continue
		var price := float(w[c])
		var prod := productivity(u, c)
		var risk := risk_cost(u, c)
		var terms := f * price * prod
		var utility := (terms - risk) / maxf(0.001, top_value) + float(S["households"]["taste_scale"]) * float(ts.get(c, 0.0))
		if terms <= risk or utility <= float(S["households"]["leisure"]): continue
		rows.append({"choice": c, "weight": price, "productivity": prod, "taste": float(ts.get(c, 0.0)), "risk": risk, "value": utility})
	rows.sort_custom(func(a, b): return float(a["value"]) > float(b["value"]) or (float(a["value"]) == float(b["value"]) and str(a["choice"]) < str(b["choice"])))
	var chosen: Dictionary = {}
	var runner: Dictionary = {}
	var top: Array = []
	for row in rows:
		if row["choice"] == winner: chosen = row
		elif runner.is_empty() or float(row["value"]) > float(runner["value"]): runner = row
		if top.size() < 3: top.append(row)
	if not chosen.is_empty() and not chosen in top: top.append(chosen)
	var margin := float(chosen.get("value", 0.0)) - float(runner.get("value", 0.0))
	u.work_reason = {"choice": winner, "alternatives": top, "runner_up": str(runner.get("choice", "")), "runner_value": float(runner.get("value", 0.0)), "margin": margin, "day": sim.day()}

## Send u to the work their hand is worth most at (the one rule), or, if it can't be done (no
## field place, nothing of it within a safe walk), the next best by the same rule, counted
## before the next hand; false when nothing worth a hand can be done (rest). The Steward's and
## the self-placing idle's verb. `unbuilt`: the site waiting for builders, or null.
func place(u: E.Unit, unbuilt) -> bool:
	var w := weights(unbuilt != null)
	last = w
	var skip := {}
	while true:
		var choice: String = choose_for(u, w, skip)
		if choice == "": return false
		var ok := false
		if choice == trade_choice(u) and sim.careers.on: ok = sim.careers.go_work(u) # (their own trade, by its own verb)
		if not ok: ok = sim.set_to_work(u, "lore" if choice == "rites" else choice, unbuilt, false)
		if ok:
			record_choice(u, w, choice, skip)
			placed[choice] = int(placed.get(choice, 0)) + 1
			return true
		skip[choice] = true # (can't be done now: the next best)
	return false

## Whether u, a person with a trade, should go to it by themselves now: only when the one rule
## says their trade is their best work (careers.self_work).
func trade_pays(u: E.Unit) -> bool:
	var tc := trade_choice(u)
	if tc == "": return false
	return choose_for(u, weights(sim.site_for(u) != null), {}, false) == tc # (their own best, taste and all: no draw)

## A new round of the Steward's placements (sim._update_vice): what was placed is now in the
## jobs, so the round's count starts again; the rates are measured on the way.
func round_start(dt: float) -> void:
	_hand_out()
	_trade_prices(dt)
	_record_trend()
	_pay(dt)
	placed.clear()
	var h := hands_now()
	measure(h, dt)
	var k := clampf(dt / float(S["work"]["avg_secs"]), 0.0, 1.0)
	for c in S["work"]["hand_needs"]: avg_hands[c] = lerpf(float(avg_hands.get(c, 0.0)), float(h.get(c, 0)), k)
	for gd in GOODS:
		if not GOODS[gd].has("uses"): continue
		var users := 0.0
		for res in GOODS[gd]["uses"]: users += float(h.get(res, 0))
		avg_users[gd] = lerpf(float(avg_users.get(gd, users)), users, k)
	# daily goods are used up: wear of what is wanted, a day
	var g := str(S["comfort"]["good"])
	if float(sim.stock.get(g, 0.0)) > 0.0:
		sim.stock[g] = maxf(0.0, float(sim.stock[g]) - comfort_want() * float(S["comfort"]["wear"]) * dt / D.DAY_LEN)

var next_try := {} # person id -> when they next look for work by themselves

## With no Steward to place them, an idle grown-up chooses their own work by the one rule,
## after self_secs of idleness, by day near home (the Steward is quicker and counts each
## placement before the next; without one the tribe still works, a little less well).
## Returns true if they set off (sim.unit_idle).
func self_work(u: E.Unit) -> bool:
	if u.role != "" or u.sick > 0.0 or sim.rest_time() or not D.same_side(u.pos, u.home): return false
	var st = sim.unit_by_id(sim.vice.get("steward", -1))
	if st != null and not st.dead and steward_places(u): return false # (the Steward places their share of the idle)
	if u.pos.distance_to(u.home) > float(sim.RULES["vice"]["steward_reach"]): return false
	var t := float(next_try.get(u.id, -1.0))
	if t < 0.0:
		next_try[u.id] = sim.time + float(S["work"]["self_secs"])
		return false
	if sim.time < t: return false
	next_try.erase(u.id)
	if place(u, sim.site_for(u)): return true
	next_try[u.id] = sim.time + float(S["work"]["self_secs"]) * 4.0 # (nothing worth a hand can be done: rest, and look again later)
	return false

# ------------------------------------------------------------------ goods that wear (model §3.1)
## Whether the tribe can make `good` now (its `when`).
func can_make(good: String) -> bool:
	if not GOODS.has(good): return false
	var w: Dictionary = GOODS[good].get("when", {})
	if not sim.in_tick() or not _known_only(w): return sim.story.holds(w)
	var key := [sim._cache_serial, sim.techs.size()] # (asked for every person at work, every tick: kept for the tick while no tech is learned)
	if key != _cache_make_key:
		_cache_make = {}
		_cache_make_key = key
	if not _cache_make.has(good): _cache_make[good] = sim.story.holds(w)
	return _cache_make[good]
var _cache_make := {}
var _cache_make_key: Array = []

## Whether a condition reads nothing but the methods known (its answer can only change when
## one is learned): only those are kept by can_make().
static func _known_only(w: Dictionary) -> bool:
	for k in w:
		if k != "tech": return false
	return true

## How many of `good` the tribe wants: per_worker for each who uses it: the hands at the work
## it serves (averaged over the rounds), or for a good `for` all, everyone. The grown-ups'
## count is kept for the tick: the Steward's round asks for it for every good and hand placed.
var _cache_grown := 0
var _cache_grown_t := -1.0
func _grown_ups() -> int:
	if sim.in_tick() and _cache_grown_t == sim.time: return _cache_grown
	var n := 0
	for u in sim.living():
		if u.role != "child": n += 1
	_cache_grown = n
	_cache_grown_t = sim.time if sim.in_tick() else -1.0
	return n
func good_target(good: String) -> float:
	var n: float
	if GOODS[good].get("for", "") == "all": n = float(sim.living().size()) # (a good for all is wanted by children too)
	elif GOODS[good].has("uses"): n = float(avg_users.get(good, 0.0)) # (a tool is wanted by those at the work it serves, not by everyone)
	else: n = float(_grown_ups())
	return maxf(1.0, n * float(GOODS[good]["per_worker"]))

## How much of `good` the living own between them (households stage 4: goods are owned).
## Kept for the tick: the stores' spoilage asks every tick.
var _cache_owned := {}
var _cache_owned_t := -1.0
func owned_total(good: String) -> float:
	if not (sim.in_tick() and _cache_owned_t == sim.time):
		_cache_owned = {}
		for f in sim.fam.list:
			if not sim.fam.alive(f): continue
			for g in f.goods: _cache_owned[g] = float(_cache_owned.get(g, 0.0)) + float(f.goods[g])
		_cache_owned_t = sim.time if sim.in_tick() else -1.0
	return float(_cache_owned.get(good, 0.0))

## A good's coverage for the tribe: what the households own and what is in store against what
## the tribe wants (the planner's view; the effects are each owner's own: own_coverage).
func coverage_of(good: String) -> float:
	return clampf((float(sim.stock.get(good, 0.0)) + owned_total(good)) / good_target(good), 0.0, 1.0)

## How well u is provided with `good`: what their family owns against what its members who
## want it (users()) want, per_worker each.
func own_coverage(u: E.Unit, good: String) -> float:
	var f = sim.fam.of(u)
	return clampf(float(f.goods.get(good, 0.0)) / (float(GOODS[good]["per_worker"]) * float(users(f, good))), 0.0, 1.0)

## How many of f's living members want `good` (a good for all: everyone; else the grown-ups), at least 1.
func users(f: E.Family, good: String) -> int:
	if f.members.size() <= 1: return 1
	var ms: Array = sim.fam.living_members(f)
	if ms.size() <= 1: return 1
	var all: bool = GOODS[good].get("for", "") == "all"
	var n := 0
	for m in ms:
		if all or m.role != "child": n += 1
	return maxi(1, n)

## How much faster the goods make the work on `res` go for the tribe: 1 + (max - 1) x B(coverage),
## for each good that `uses` it (the planner's and a forecast's view; a worker's own is tool_mult_for).
func tool_mult(res: String) -> float:
	var m := 1.0
	for g in GOODS:
		if res in GOODS[g].get("uses", []) and can_make(g): m *= 1.0 + (float(GOODS[g]["max"]) - 1.0) * M.benefit(coverage_of(g))
	return m

## How much faster u's own work on `res` goes with the tools they own: 1 + (max - 1) x
## B(own coverage), for each good that `uses` it. 1 for a good the tribe can't make yet.
func tool_mult_for(u: E.Unit, res: String) -> float:
	var m := 1.0
	for g in GOODS:
		if res in GOODS[g].get("uses", []) and can_make(g): m *= 1.0 + (float(GOODS[g]["max"]) - 1.0) * M.benefit(own_coverage(u, g))
	return m

## How hard the cold bites u, by the goods they wear against it (cloth): 1 - (1 - cold) x
## B(own coverage).
func cold_mult_for(u: E.Unit) -> float:
	var m := 1.0
	for g in GOODS:
		if GOODS[g].has("cold") and can_make(g): m *= 1.0 - (1.0 - float(GOODS[g]["cold"])) * M.benefit(own_coverage(u, g))
	return m

## Hand out what is in store (households stage 4, society.md §14.31): whole pieces, to those
## who have least of a good first (a good for all: everyone; a tool: the grown-ups, those at
## the work it serves before others), each
## until they have what one person wants. A household pays its share keep of the price from its
## purse (a child's, its parent's), the commons the rest; one that can't pay goes without. In a
## band (keep 0) it is sharing. The goods of those no longer living go back to the store.
func _hand_out() -> void:
	for f in sim.fam.list:
		if f.goods.is_empty() or sim.fam.alive(f): continue
		for g in f.goods: sim.stock[g] = float(sim.stock.get(g, 0.0)) + float(f.goods[g]) # (what a family that died out or left owned goes back to the store)
		f.goods = {}
	var k := keep_now()
	for g in GOODS:
		if float(sim.stock.get(g, 0.0)) < 1.0: continue
		var per := float(GOODS[g]["per_worker"])
		var all: bool = GOODS[g].get("for", "") == "all"
		var want: Array = sim.living().filter(func(u): return (all or u.role != "child") and _held(u, g) < per)
		if want.is_empty(): continue
		var uses: Array = GOODS[g].get("uses", [])
		var key := {} # (least owned first; of those, a tool to those at the work it serves)
		for u in want: key[u.id] = _held(u, g) * 2.0 + (0.0 if uses.is_empty() or choice_of(u.job) in uses else 1.0)
		want.sort_custom(func(a, b): return float(key[a.id]) < float(key[b.id]) or (float(key[a.id]) == float(key[b.id]) and a.id < b.id))
		var cost := price_of(g) * k
		for u in want:
			if float(sim.stock[g]) < 1.0: break
			if _held(u, g) >= per: continue # (their family got one for them already this round)
			if not pay_for(u, g, cost): continue # (can't pay: goes without)
			sim.stock[g] = float(sim.stock[g]) - 1.0
		_cache_owned_t = -1.0

## Who pays for a piece u's family gets: u, or for a child of a family with no grown-up in it,
## their living parent.
func _payer(u: E.Unit) -> E.Unit:
	if u.role == "child" and not sim.fam.has_grown(sim.fam.of(u)):
		var par = sim.unit_by_id(u.parent_id)
		if par != null and not par.dead: return par
	return u

## A piece of good g for u's family, paid for at `cost` from the payer's family purse (one
## that can't pay goes without: false): to the commons (the public purse), or with `seller`
## (a family selling over a market stall, marketplace.gd sell()) to them, which the caller
## pays. The sale is trade (methods.trade_practice) and the market's turnover.
func pay_for(u: E.Unit, g: String, cost: float, seller: E.Family = null) -> bool:
	var f = sim.fam.of(u)
	if cost > 0.0:
		var payer := _payer(u)
		var pf = sim.fam.of(payer)
		if pf.purse < cost: return false
		pf.purse -= cost
		sim.fam.note_brought(pf, u if pf == f else payer, -cost)
		if seller == null: public_purse += cost
		note_trade(payer, cost)
		sim.mkt.note(cost, g, 1.0)
	f.goods[g] = float(f.goods.get(g, 0.0)) + 1.0
	_cache_owned_t = -1.0
	return true

## Who buys a piece of good g sold at `cost` by `seller`'s family (a market stall): the one
## the stores would hand it to first (least owned, a tool to those at the work it serves) whose
## family can pay, not of the seller's family; null: nobody.
func buyer_for(g: String, cost: float, seller: E.Family) -> E.Unit:
	var per := float(GOODS[g]["per_worker"])
	var all: bool = GOODS[g].get("for", "") == "all"
	var uses: Array = GOODS[g].get("uses", [])
	var best: E.Unit = null
	var best_k := INF
	for u in sim.living():
		if not all and u.role == "child": continue
		var held := _held(u, g)
		if held >= per or sim.fam.of(u) == seller: continue
		var key := held * 2.0 + (0.0 if uses.is_empty() or choice_of(u.job) in uses else 1.0)
		if key > best_k or (key == best_k and u.id > best.id): continue
		if cost > 0.0 and sim.fam.of(_payer(u)).purse < cost: continue
		best = u
		best_k = key
	return best

## How much of good g u's family holds for each member who wants it.
func _held(u: E.Unit, g: String) -> float:
	var f = sim.fam.of(u)
	return float(f.goods.get(g, 0.0)) / float(users(f, g))

## How fast stored food spoils, by the goods it is kept in (pots): 1 - (1 - spoil) x B(coverage).
## In place of pottery's flat halving while the society model is on (sim.spoil_rate).
func spoil_mult() -> float:
	var m := 1.0
	for g in GOODS:
		if GOODS[g].has("spoil") and can_make(g): m *= 1.0 - (1.0 - float(GOODS[g]["spoil"])) * M.benefit(coverage_of(g))
	return m

## How hard the cold bites, by the goods worn against it (cloth): 1 - (1 - cold) x B(coverage).
func cold_mult() -> float:
	var m := 1.0
	for g in GOODS:
		if GOODS[g].has("cold") and can_make(g): m *= 1.0 - (1.0 - float(GOODS[g]["cold"])) * M.benefit(coverage_of(g))
	return m

## Goods wear with use: each owner at the work a good serves wears `wear` of theirs a day (a
## good for all, everyone); what is in store doesn't wear.
var _wear_t := 0.0
var _round_t := 0.0
func tick(dt: float) -> void:
	_round_t += dt # (the round of placements, with or without a Steward: what was placed is in the jobs now, and the rates are measured)
	if _round_t >= float(sim.RULES["vice"]["every"]):
		round_start(_round_t)
		_round_t = 0.0
	household_builds(dt)
	keep_homes(dt)
	_brew(dt)
	_ventures(dt)
	_disputes(dt)
	_patronage(dt)
	_wear_t += dt
	if _wear_t < 1.0: return
	var step := _wear_t
	_wear_t = 0.0
	for u in sim.living(): # (a family's goods wear with each member's use: a good for all on everyone, a tool at the work it serves)
		var f = sim.fam.of(u)
		if f.goods.is_empty(): continue
		var c := choice_of(u.job) if not u.job.get("leisure", false) else ""
		for g in f.goods:
			var gd: Dictionary = GOODS.get(g, {})
			if gd.is_empty(): continue
			if gd.get("for", "") == "all" or c in gd.get("uses", []):
				f.goods[g] = maxf(0.0, float(f.goods[g]) - float(gd["wear"]) * step / D.DAY_LEN)
	_cache_owned_t = -1.0

## The price of making `good` (the one rule): what one more maker's day saves, the rise in the
## multiplier times the hands on the work it serves, each valued at the best use of a hand
## (the greatest of the other weights), every day the goods last (1 / wear): a tool is worth
## the time it gives back over its life. With hands to spare (nothing else weighs), nothing.
func good_weight(good: String, w: Dictionary, hands: Dictionary, raw := false) -> float:
	if not can_make(good) or (not raw and not makeable(good)): return 0.0 # (raw: as if its material were in hand, the worth input_weight passes on)
	var gd: Dictionary = GOODS[good]
	var made := float(S["work"]["job_secs"]) / float(gd["work"]) # (a full-time maker's day)
	var target := good_target(good)
	var c := clampf((float(sim.stock.get(good, 0.0)) + owned_total(good) + float(hands.get(good, 0)) * made) / target, 0.0, 1.0) # (what is owned and in store, and what the makers at it now will add: the price falls as makers are placed, like every other need's)
	var dc := made / target
	if gd.has("spoil"): # (stored food keeps: food's value, the more so with the stores to keep)
		return value("food_now") * 0.3 * float(sim.living().size()) * (M.benefit(c + dc) - M.benefit(c))
	var gain := next_gain(good, float(sim.stock.get(good, 0.0)) + float(hands.get(good, 0)) * made, made) # (owned goods: a maker's day goes to the next who lack it most, after what is in store and being made)
	if gd.has("cold"): # (worn against the cold: warmth's value to each who gets it, the more so with a winter ahead)
		var winter_ahead := 1.0 if 3 in horizon() else 0.5
		return value("warmth") * gain * winter_ahead
	var best := 0.0
	for k in w: best = maxf(best, float(w[k]))
	var life := 1.0 / maxf(0.01, float(gd["wear"])) # (a good saves time every day it lasts: its worth is the stream, days of use until worn out)
	return (float(gd["max"]) - 1.0) * gain * best * life

## What one more hand at material `x` is worth (work.inputs, docs/simulation.md §9.3): each good
## made from it passes on its worth a piece (its weight as if the material were in hand, per
## piece a maker's day makes), per unit the piece takes, at the material's share of the labour
## in a piece (its hand-days against the maker's: the rest is the maker's); the material the pieces still wanted
## call for (after what is owned, in store and being made) is its demand, covered by what is in
## store and the hands bringing it in. The best of the goods' worth a unit, so a material is
## never worth less than its best use. 0 while nothing made from it is wanted.
func input_weight(x: String, w: Dictionary, hands: Dictionary) -> float:
	var need := 0.0
	var val := 0.0
	for g in GOODS:
		if not can_make(g): continue
		var per := float(GOODS[g]["cost"].get(x, 0.0))
		if per <= 0.0: continue
		var made := float(S["work"]["job_secs"]) / float(GOODS[g]["work"])
		var gw := good_weight(g, w, hands, true)
		if gw <= 0.0: continue
		var t_in := per / maxf(1e-6, rate_of(x)) # (hand-days to bring in a piece's material, against a maker's to make it: the piece's worth is shared by the labour in it, never counted whole twice)
		val = maxf(val, gw / made / per * t_in / (t_in + 1.0 / made))
		need += maxf(0.0, good_target(g) - float(sim.stock.get(g, 0.0)) - owned_total(g) - float(hands.get(g, 0)) * made) * per
	if need <= 0.0 or val <= 0.0: return 0.0
	var r := rate_of(x)
	var have := float(sim.stock.get(x, 0.0)) + float(hands.get(x, 0)) * r
	return val * need * M.gain(have / need, r, need)

## The own coverages of those a piece of `good` would serve, least first (a good for all:
## everyone; a tool: the grown-ups at the work it serves, for only they gain by it). Kept for
## the tick: the Steward prices it for every hand placed.
var _cache_needy := {}
var _cache_needy_t := -1.0
func needy(good: String) -> Array:
	if not (sim.in_tick() and _cache_needy_t == sim.time):
		_cache_needy = {}
		_cache_needy_t = sim.time if sim.in_tick() else -1.0
	if _cache_needy.has(good): return _cache_needy[good]
	var uses: Array = GOODS[good].get("uses", [])
	var all: bool = GOODS[good].get("for", "") == "all"
	var out: Array = []
	for u in sim.living():
		if not all and (u.role == "child" or not choice_of(u.job) in uses): continue
		var c := own_coverage(u, good)
		if c < 1.0: out.append(c)
	out.sort()
	_cache_needy[good] = out
	return out

## What `pieces` more of `good` gain those it serves (owned goods: each piece to the next who
## lack it most, after `queued` pieces in store and being made): the sum of the rise in each
## recipient's benefit, B(c + 1 / per_worker) - B(c).
func next_gain(good: String, queued: float, pieces: float) -> float:
	var cs := needy(good)
	var per := float(GOODS[good]["per_worker"])
	var i := int(floor(queued))
	var gain := 0.0
	var left := pieces
	while left > 0.0 and i < cs.size():
		var c := float(cs[i])
		gain += (M.benefit(minf(1.0, c + 1.0 / per)) - M.benefit(c)) * minf(1.0, left)
		left -= 1.0
		i += 1
	return gain

## Send u to make `good` at home, indoors (their own hut, else the nearest of ours). False if
## it can't be made now (unknown, or the stores can't pay its cost).
## What a piece of `good` is made from at `s`: a workshop's own `input` (structures.json
## workshop.input: a tannery sews from hides), else the good's cost (cloth: fibre).
func recipe(good: String, s: E.Structure = null) -> Dictionary:
	if s != null:
		var ws: Dictionary = D.STRUCTURES[s.type].get("workshop", {})
		if str(ws.get("good", "")) == good and ws.has("input"): return ws["input"]
	return GOODS[good]["cost"]

## The workshop types that make `good` (structures.json workshop.good), in a fixed order.
var _cache_shops := {}
func shop_types(good: String) -> Array:
	if not _cache_shops.has(good):
		var ts: Array = D.STRUCTURES.keys().filter(func(k): return str(D.STRUCTURES[k].get("workshop", {}).get("good", "")) == good)
		ts.sort()
		_cache_shops[good] = ts
	return _cache_shops[good]

## Whether a piece of `good` can be made now from what is in store: from its own cost, or at
## one of our workshops from that workshop's input.
func makeable(good: String) -> bool:
	if not can_make(good): return false
	if sim.can_afford(GOODS[good]["cost"]): return true
	for t in shop_types(good):
		var ws: Dictionary = D.STRUCTURES[t]["workshop"]
		if ws.has("input") and sim.can_afford(ws["input"]) and not sim.built_of(t).is_empty(): return true
	return false

func assign_craft(u: E.Unit, good: String) -> bool:
	if not makeable(good): return false
	var hut = workshop_for(u, good)
	if hut == null and not sim.can_afford(GOODS[good]["cost"]): return false # (only a workshop's input is in store, and none has room)
	if hut == null: hut = sim.mkt.stall_for(u) # (no workshop: a free stall at the market, by day)
	if hut == null: hut = sim.own_hut(u)
	if hut == null: return false
	sim.set_job(u, {"type": "craft", "good": good, "struct_id": hut.id, "t": 0.0})
	var sm := shop_makers()
	sm[hut.id] = int(sm.get(hut.id, 0)) + 1 # (the next asked this tick sees the place taken)
	sim.give_shift(u)
	return true

## The craft job: walk home (or to the workshop, or the market's stall), go inside, work the
## piece; when it is done, pay its cost and the good is in store (at a stall, sold there:
## marketplace.gd sell()); then the next piece, until the stint ends (a stall's at nightfall).
func do_craft(u: E.Unit, j: Dictionary, dt: float) -> void:
	var hut = sim.struct_by_id(int(j.get("struct_id", -1)))
	var gd: Dictionary = GOODS.get(str(j.get("good", "")), {})
	if hut == null or not hut.built or gd.is_empty():
		u.inside = -1
		sim.set_job(u, {})
		return
	if u.inside < 0 and not sim.approach(u, hut.pos, 10, dt):
		u.act = "Walking to work"
		return
	u.inside = hut.id
	u.pos = hut.pos
	u.act = str(gd["act"])
	u.doing = str(gd["doing"])
	var ws: Dictionary = D.STRUCTURES[hut.type].get("workshop", {})
	var at_shop: bool = str(ws.get("good", "")) == str(j.get("good", ""))
	var stall: Dictionary = D.STRUCTURES[hut.type].get("market", {})
	if not stall.is_empty() and sim.rest_time(): # (the market closes at nightfall)
		u.inside = -1
		sim.set_job(u, {})
		return
	var mult: float = float(ws["mult"]) * sim.inv.mul("venture") if at_shop else (float(stall["mult"]) if not stall.is_empty() else 1.0)
	j["t"] = float(j.get("t", 0.0)) + dt * sim.work_mul(u) * sim.skill_mult(u.lv(str(gd["skill"]))) * known_mult(u, str(j.get("good", ""))) * mult
	if float(j["t"]) < float(gd["work"]): return
	j["t"] = 0.0
	if not sim.spend(recipe(str(j["good"]), hut if at_shop else null)):
		u.inside = -1
		sim.set_job(u, {}) # (nothing left to make it from)
		return
	var g: String = str(j["good"])
	note_yield(g, 1.0)
	if stall.is_empty() or not sim.mkt.sell(u, g, hut): sim.stock[g] = float(sim.stock.get(g, 0.0)) + 1.0 # (unsold at the stall: to the stores)
	if at_shop and hut.household >= 0 and hut.household != sim.fam.of(u).id: # (the maker's family pays the workshop's family its fee)
		var owner = owner_of(hut)
		if owner != null:
			var mf = sim.fam.of(u)
			var fee := minf(maxf(0.0, mf.purse), float(ws["fee"]) * price_of(g))
			mf.purse -= fee
			sim.fam.note_brought(mf, u, -fee)
			owner.purse += fee
			note_trade(sim.fam.head(owner), fee)
			sim.mkt.note(fee)
	sim.gain_xp(u, str(gd["skill"]), 1.0)
	if float(j.get("shift_end", INF)) <= sim.time:
		u.inside = -1
		sim.set_job(u, {}) # (the stint is over: a new look at what is needed)

## A built workshop for `good` in u's settlement with room for one more maker and its input
## in store (recipe()), or null.
func workshop_for(u: E.Unit, good: String) -> E.Structure:
	var at: Vector2 = sim.settlement_of(u.home)
	var best: E.Structure = null
	var makers := shop_makers()
	for s in sim.buildings_of(at):
		var ws: Dictionary = D.STRUCTURES[s.type].get("workshop", {})
		if str(ws.get("good", "")) != good: continue
		if int(makers.get(s.id, 0)) >= int(ws["hands"]) or not sim.can_afford(recipe(good, s)): continue
		if best == null or s.pos.distance_to(u.home) < best.pos.distance_to(u.home): best = s
	return best

## Makers at each building now (structure id -> count): counted once a tick, not per question.
var _cache_shop_makers := {}
var _cache_shop_makers_t := -1.0
func shop_makers() -> Dictionary:
	if sim.in_tick() and _cache_shop_makers_t == sim.time: return _cache_shop_makers
	var out := {}
	for o in sim.living():
		if o.job.get("type", "") == "craft": out[int(o.job.get("struct_id", -1))] = int(out.get(int(o.job.get("struct_id", -1)), 0)) + 1
	_cache_shop_makers = out
	_cache_shop_makers_t = sim.time if sim.in_tick() else -1.0
	return out

# ------------------------------------------------------------------ health, a service (model §4)
## The civic workplace for a kind of work, from society.json indoor_work, in the settlement
## where u lives: their own house when `home` (art), else of its `buildings` tried in order the
## nearest of the first type that stands. Null when none does: the job keeps its outdoor spot.
func indoor_site(u: E.Unit, work: String) -> E.Structure:
	var spec: Dictionary = S.get("indoor_work", {}).get(work, {})
	var town: Vector2 = sim.settlement_of(u.home)
	var at: Vector2 = sim.home_spot(u)
	if bool(spec.get("home", false)):
		var h: E.Structure = sim.own_hut(u)
		if h != null and sim.settlement_of(h.pos) == town: return h
	for type in spec.get("buildings", []): # (in the order given: the first type that stands, its nearest)
		var best: E.Structure = null
		var best_d := INF
		for s in sim.built_of(str(type)):
			if sim.settlement_of(s.pos) != town: continue
			var d: float = s.pos.distance_to(at)
			if best == null or d < best_d:
				best = s
				best_d = d
		if best != null: return best
	return null

## Send u to tend the sick. With a healer's house in their settlement and someone sick
## within the healer's reach of it, the healer works inside it, tending those round it;
## otherwise they go to the sick person nearest home. False when nobody is sick.
func assign_heal(u: E.Unit) -> bool:
	var clinic: E.Structure = indoor_site(u, "heal")
	var origin: Vector2 = clinic.pos if clinic != null else u.home
	var best = null
	for o in sim.living():
		if o.sick > 0.0 and o != u and sim.time >= o.tended_t and (best == null or o.pos.distance_to(origin) < best.pos.distance_to(origin)): best = o
	if best == null: return false
	var rr := float(sim.hz.C["sickness"]["recover"]["healer_radius"])
	if clinic != null and best.pos.distance_to(clinic.pos) > rr:
		# (nobody sick within the clinic's reach: tend the nearest to home where they lie)
		clinic = null
		best = null
		for o in sim.living():
			if o.sick > 0.0 and o != u and sim.time >= o.tended_t and (best == null or o.pos.distance_to(u.home) < best.pos.distance_to(u.home)): best = o
	var j := {"type": "heal", "patient_id": best.id, "until": sim.time + float(S["work"]["heal"]["stint"])}
	if clinic != null:
		j["indoor_id"] = clinic.id
		j["at"] = clinic.pos
	sim.set_job(u, j)
	return true

## The heal job: go to the patient, and tend them and the sick round them (up to `patients`,
## within the healer's radius) until the stint ends or nobody near is sick.
func do_heal(u: E.Unit, j: Dictionary, dt: float) -> void:
	var p = sim.unit_by_id(int(j.get("patient_id", -1)))
	if p == null or p.dead or p.sick <= 0.0 or sim.time >= float(j.get("until", 0.0)):
		u.inside = -1
		sim.set_job(u, {}) # (well again, gone, or the stint is over: a new look at what is needed)
		return
	var rr := float(sim.hz.C["sickness"]["recover"]["healer_radius"])
	if j.has("indoor_id"):
		if not sim.enter_indoor(u, j, dt, 10):
			u.act = "Walking to the healer's house"
			return
	else:
		if not sim.approach(u, p.pos, rr * 0.4, dt):
			u.act = "Walking to work"
			return
	u.act = str(S["work"]["heal"]["act"])
	u.doing = "heal"
	var n := 0
	for o in sim.units_near(u.pos, rr):
		if o.dead or o.sick <= 0.0 or n >= int(S["work"]["heal"]["patients"]): continue
		o.tended_t = sim.time + 1.0
		n += 1
	sim.gain_xp(u, "lore", dt * 0.05)

# ------------------------------------------------------------------ safety (model §4.1)
## Safety's coverage, a stock against a pressure: the standing strength of everyone able to
## fight (threat.gd's force: their health and blows, weapons and mastery folded in) against
## the force wanted for the biggest band a clan that may raid us could send now
## (rivals.expected_band, threat.need), 1 with no such clan; and at most the coverage against
## the danger remembered round the village (danger.gd coverage()). Once a round of the Steward's
## placements (vice.every): the force walks everyone able, which is dear in a town.
var _cache_safety := 1.0
var _cache_safety_t := -1e9
func safety_coverage() -> float:
	if sim.time - _cache_safety_t < float(sim.RULES["vice"]["every"]) and sim.time >= _cache_safety_t: return _cache_safety
	_cache_safety_t = sim.time
	var band: Array = sim.rivals.expected_band()
	if band.is_empty():
		_cache_safety = sim.danger.coverage() # (danger remembered round the village: danger.gd)
		return _cache_safety
	var able: Array = sim.living().filter(func(u): return sim.threat.able(u) or u.job.get("type", "") == "train")
	var want: float = sim.threat.need(band, sim.wall_def(D.VILLAGE)) # (a wall round the village: the raiders' blows land softer on those inside)
	_cache_safety = minf(1.0 if want <= 0.0 else clampf(sim.threat.force(able, band, want) / want, 0.0, 1.0), sim.danger.coverage())
	return _cache_safety

## Safety's demand in hands, for a game master: the squad threat.gd would send against that band.
func safety_need_hands() -> float:
	var band: Array = sim.rivals.expected_band()
	return 0.0 if band.is_empty() else float(sim.threat.squad(band, sim.living().filter(func(u): return sim.threat.able(u))).size())

## Send u to train for war: sparring at the weapon rack (else by the fire) for a stint.
func assign_train(u: E.Unit) -> bool:
	var rack = null
	for s in sim.built_of("weapon_rack"):
		if rack == null or s.pos.distance_to(u.home) < rack.pos.distance_to(u.home): rack = s
	var indoor: E.Structure = indoor_site(u, "train")
	var at: Vector2 = indoor.pos if indoor != null else (rack.pos if rack else u.home)
	if indoor == null and rack == null:
		var fire = sim.nearest_serving("gather", u.home)
		if fire: at = fire.pos
	var j := {"type": "train", "at": at + Vector2(randf_range(-30, 30), randf_range(20, 40)), "until": sim.time + float(S["work"]["train"]["stint"])}
	if indoor != null:
		j["at"] = indoor.pos
		j["indoor_id"] = indoor.id
	sim.set_job(u, j)
	return true

func do_train(u: E.Unit, j: Dictionary, dt: float) -> void:
	if sim.time >= float(j.get("until", 0.0)):
		u.inside = -1
		sim.set_job(u, {})
		return
	if not sim.enter_indoor(u, j, dt, 8):
		u.act = "Walking to work"
		return
	u.act = str(S["work"]["train"]["act"])
	u.doing = "spar"
	sim.arms.practice(u, str(sim.arms.wielded(u).get("id", "")), float(S["work"]["train"]["arms_xp"]) * dt)
	sim.gain_xp(u, "combat", dt * 0.05)

# ------------------------------------------------------------------ order (model §6)
## Whether the tribe has an institution of order (the Council Ring, the Tribal Code).
func has_institutions() -> bool:
	for c in S["order"]["institutions"]:
		if sim.story.holds(c): return true
	return false

## 1 if a Steward stands (they keep order as well as placing hands), else 0.
func _steward_keeps() -> float:
	var st = sim.unit_by_id(sim.vice.get("steward", -1))
	return 1.0 if st != null and not st.dead else 0.0

## Order's demand in keepers' hands now (model §6): coordination from the first Steward on and
## disputes past the face-to-face limit, over a keeper's span (an informal keeper's shrinks
## past n1, an institution's doesn't).
func order_demand_hands() -> float:
	var o: Dictionary = S["order"]
	var n: float = sim.living().size()
	return M.order_demand(n, float(o["a_c"]), float(o["a_d"]), float(o["n0"]), float(o["k"]), _steward_keeps() > 0.0) / (M.order_span(n, float(o["n1"]), has_institutions(), float(o["code_mult"])) * sim.inv.mul("order_span")) * (1.0 + float(S["consequences"]["order"]) * spread_gini()) # (the more the purses differ, the more watching work needs: households stage 5)

## Order's coverage: the keepers (the Steward, those at keep_order) against its demand.
var _cache_order := 1.0
var _cache_order_t := -10.0
func order_coverage() -> float:
	if sim.time - _cache_order_t < 1.0 and sim.time >= _cache_order_t: return _cache_order
	_cache_order_t = sim.time
	var d := order_demand_hands()
	var k := _steward_keeps()
	for u in sim.living():
		if u.job.get("type", "") == "keep_order": k += 1.0
	_cache_order = 1.0 if d <= 0.0 else clampf(k / d, 0.0, 1.0)
	return _cache_order

## How fast work goes for order's sake (the labour channel, model §5): disputes nobody settles
## waste `waste` of the work at worst, 1 - waste x (1 - B(coverage)).
func order_mult() -> float:
	return 1.0 - float(S["order"]["waste"]) * (1.0 - M.benefit(order_coverage()))

## Send u to keep the peace by the fire for a stint.
func assign_keep_order(u: E.Unit) -> bool:
	var ring: E.Structure = indoor_site(u, "order")
	var fire = sim.nearest_serving("gather", u.home)
	var at: Vector2 = ring.pos if ring != null else (fire.pos if fire else u.home)
	var j := {"type": "keep_order", "at": at + Vector2(randf_range(-30, 30), randf_range(20, 40)), "until": sim.time + float(S["order"]["stint"])}
	if ring != null:
		j["at"] = ring.pos
		j["indoor_id"] = ring.id
	sim.set_job(u, j)
	return true

func do_keep_order(u: E.Unit, j: Dictionary, dt: float) -> void:
	if sim.time >= float(j.get("until", 0.0)):
		u.inside = -1
		sim.set_job(u, {})
		return
	if not sim.enter_indoor(u, j, dt, 8):
		u.act = "Walking to work"
		return
	u.act = str(S["order"]["act"])
	u.doing = "council"
	sim.gain_xp(u, "lore", dt * 0.03)
	sim.evo.practice(u, "lead", dt * 0.2)

# ------------------------------------------------------------------ comfort and the standard (model §10)
## The daily goods the tribe wants in use now: the level's wants per head.
func comfort_want() -> float:
	var cm: Dictionary = S["comfort"]
	return float(sim.living().size()) * float(cm["wants"].get(level(), cm["wants"]["camp"]))

## Comfort's coverage: the goods in store against what is wanted.
func comfort_coverage() -> float:
	var w := comfort_want()
	return 1.0 if w <= 0.0 else clampf(float(sim.stock.get(str(S["comfort"]["good"]), 0.0)) / w, 0.0, 1.0)

## Spirit's coverage: the hands at the rites (averaged) against the level's hands per head.
func spirit_coverage() -> float:
	var d := float(S["levels"][level()]["hands"].get("spirit", 0.0)) * float(sim.living().size())
	return 1.0 if d <= 0.0 else clampf(float(avg_hands.get("rites", 0.0)) / d, 0.0, 1.0)

## The standard of living, 0..1 (model §10): the mean benefit of the needs society.json
## comfort.standard names (food today, beds, comfort, spirit, health, order). Once a second.
var _cache_standard := 1.0
var _cache_standard_t := -10.0
func standard() -> float:
	if sim.time - _cache_standard_t < 1.0 and sim.time >= _cache_standard_t: return _cache_standard
	_cache_standard_t = sim.time
	var n: float = maxf(1.0, sim.living().size())
	var sick := 0.0
	for u in sim.living():
		if u.sick > 0.0: sick += 1.0
	var c := {"food": clampf(float(sim.stock["food"]) / maxf(1.0, food_demand(sim.hz.season_idx())), 0.0, 1.0),
		"shelter": clampf(float(sim.pop_cap()) / n, 0.0, 1.0), "comfort": comfort_coverage(), "spirit": spirit_coverage(),
		"health": 1.0 - sick / n, "order": order_coverage()}
	var t := 0.0
	var k := 0
	for need in S["comfort"]["standard"]:
		t += M.benefit(float(c.get(need, 1.0)))
		k += 1
	_cache_standard = t / maxf(1.0, k)
	return _cache_standard

## The standard's sway on the tribe's mood (folk.mood_target), with the society model on.
func mood_term() -> float:
	var cm: Dictionary = S["comfort"]
	return float(cm["mood"]) * (standard() - float(cm["ref"])) * 2.0 - float(S["consequences"]["envy"]["mood"]) * spread_gini() # (and the spread of the purses: households stage 5)

# ------------------------------------------------------------------ the cookhouse (model §4.2)
## Hands the cookhouses could take (structures.json cooks.hands each) and the cooks it takes to
## feed everyone (people over cooks.serves), whichever is less: 0 with no cookhouse.
func cook_need_hands() -> float:
	var places := 0.0
	var serves := 20.0
	for t in D.STRUCTURES:
		var ck = D.STRUCTURES[t].get("cooks", null)
		if ck == null: continue
		serves = float(ck["serves"])
		places += float(ck["hands"]) * sim.built_of(t).size()
	return minf(places, float(sim.living().size()) / maxf(1.0, serves))

## How much the tribe eats, for the cooking (sim.unit_needs): 1 - (1 - hunger) x B(coverage), the
## cooks against the people they could feed. Once a second (asked for everyone every tick).
var _cache_hunger := 1.0
var _cache_hunger_t := -10.0
func hunger_mult() -> float:
	if sim.time - _cache_hunger_t < 1.0 and sim.time >= _cache_hunger_t: return _cache_hunger
	_cache_hunger_t = sim.time
	var d := cook_need_hands()
	var cooks := 0.0
	if d > 0.0:
		for u in sim.living():
			if u.job.get("type", "") == "cook": cooks += 1.0
	_cache_hunger = 1.0 - (1.0 - float(S["work"]["cook"]["hunger"])) * M.benefit(0.0 if d <= 0.0 else clampf(cooks / d, 0.0, 1.0))
	return _cache_hunger

## Send u to cook at the cookhouse with a free place nearest their house, within the
## Steward's reach of it (indoors, for a stint); false if none.
func assign_cook(u: E.Unit) -> bool:
	var best = null
	var at: Vector2 = sim.home_spot(u)
	var reach := float(sim.RULES["vice"]["steward"]["area_r"])
	for t in D.STRUCTURES:
		var ck = D.STRUCTURES[t].get("cooks", null)
		if ck == null: continue
		for s in sim.built_of(t):
			var n := 0
			for o in sim.living():
				if o.job.get("type", "") == "cook" and int(o.job.get("struct_id", -1)) == s.id: n += 1
			if n >= int(ck["hands"]) or s.pos.distance_to(at) > reach: continue
			if best == null or s.pos.distance_to(at) < best.pos.distance_to(at): best = s
	if best == null: return false
	sim.set_job(u, {"type": "cook", "struct_id": best.id, "until": sim.time + float(S["work"]["cook"]["stint"])})
	return true

func do_cook(u: E.Unit, j: Dictionary, dt: float) -> void:
	var s = sim.struct_by_id(int(j.get("struct_id", -1)))
	if s == null or not s.built or sim.time >= float(j.get("until", 0.0)):
		u.inside = -1
		sim.set_job(u, {})
		return
	if u.inside < 0 and not sim.approach(u, s.pos, 12, dt):
		u.act = "Walking to work"
		return
	u.inside = s.id
	u.pos = s.pos
	u.act = str(S["work"]["cook"]["act"])
	u.doing = "cook"
	sim.gain_xp(u, "craft", dt * 0.03)

# ------------------------------------------------------------------ the building plan (step 10)
## Whether a plan entry's conditions hold, the society model's way: those that say how many to
## raise (build.price_replaces) are left to the price; those that say it is possible still hold.
func plan_holds(r: Dictionary) -> bool:
	var w: Dictionary = r.get("when", {})
	var kept := {}
	for k in w:
		if not k in S["build"]["price_replaces"]: kept[k] = w[k]
	return sim.story.holds(kept)

## Whether the plan wants what entry r raises: its possibility conditions hold and its price is
## above build.min_price (improve.wanted, with the model on).
func plan_wants(r: Dictionary) -> bool:
	return plan_holds(r) and build_price(r) > float(S["build"]["min_price"])

## The price of a site being built or renovated now (sim.site_for sends builders to the dearest):
## its plan entry's build_price, a road's by the level it lays.
func site_price(s: E.Structure) -> float:
	if s.type == "roadworks":
		var lv: int = int(s.cells[0][1]) if not s.cells.is_empty() else 1
		return build_price({"road": str(sim.roads.def_of(lv).get("id", ""))}, s)
	return build_price({"structure": s.upgrade if s.reno and s.upgrade != "" else s.type}, s) # (not counting itself: a field site is not "a field already waiting")

## The price of raising what a plan entry builds (improve.gd sorts what it wants by it): the
## value of the need the building serves times how short that need is, 1 - B(coverage).
## `site`: a site of it being priced (site_price): what it adds, not counting itself.
func build_price(r: Dictionary, site: E.Structure = null) -> float:
	var b: Dictionary = S["build"]
	if r.has("road"): # (the walk saved: labour's value times the share of the work spent walking, times the time a road saves on a trail (1 - its speed over the one below), on the traffic not yet on road)
		var lv: int = sim.roads.index_of(str(r["road"]))
		var saved := 1.0 - float(sim.roads.def_of(lv - 1).get("speed", 1.0)) / maxf(1.0, float(sim.roads.def_of(lv).get("speed", 1.0)))
		return float(S["values"]["labour"]) * float(S["levels"][level()].get("walk", 0.3)) * maxf(0.0, saved) * sim.roads.unpaved_share(D.VILLAGE, sim.improve.reach(), lv)
	var t: String = str(r.get("structure", r.get("upgrade", "")))
	var sd: Dictionary = D.STRUCTURES.get(t, {})
	var n: float = maxf(1.0, sim.living().size())
	if sd.get("bridge", false): return sim.bridges.price(site) # (the labour of the walking it saves, if that repays its cost: bridges.gd)
	if t in b["one_counts"] and sim.structures.any(func(s): return s.type == t and sim.ours(s) and s != site): return 0.0 # (helps once: a second adds nothing)
	if sd.has("market"): # (the trade the markets can't carry: comfort's value times how far the trade has outgrown them)
		if not r.has("upgrade") and sim.structures.any(func(s): return sim.mkt.is_market(s.type) and sim.ours(s) and s != site): return 0.0 # (one market: it grows rather than a second being laid out)
		return value("comfort") * (1.0 - M.benefit(sim.mkt.carried() / maxf(1.0, sim.mkt.per_day())))
	if sd.has("effects") and sd["effects"].any(func(e): return e.get("stat", "") == "spoil"): # (the stores keep: food's value, the more so with a winter ahead)
		return value("food_now") * 0.3 * (1.0 if 3 in horizon() else 0.5)
	if int(sd.get("cap", 0)) > 0 and int(sd.get("store", 0)) == 0: # (beds for the people, and the room births need: a free bed each)
		return value("shelter") * (1.0 - M.benefit(float(sim.pop_cap()) / (n * float(b["shelter_margin"]) + float(b["spare_beds"]))))
	if int(sd.get("store", 0)) > 0:
		var want := food_demand(3) * float(b["winter_days"])
		return (value("food_now") * 0.5) * (1.0 - M.benefit(float(sim.food_cap()) / maxf(1.0, want)))
	if sd.has("serves") and sd["serves"].has("warmth") and t != "council_ring":
		var fires := 0.0
		for st in sim.serving("warmth"): fires += 1.0
		return value("warmth") * (1.0 - M.benefit(fires * float(b["per_fire"]) / n))
	if sd.has("worked"): # (fields and docks: while the tribe puts more hands on food than all of them have places for, those built and those being built, whatever the moment or the season)
		var places := 0
		for wt in sim.WORKED_TYPES:
			var per := int(D.STRUCTURES[wt]["worked"]["hands"])
			for f in sim.structures:
				if f.type == wt and sim.ours(f) and f != site: places += per
		if float(hands_now().get("food", 0)) < float(places): return 0.0
		return value("food_now") * (1.0 - M.benefit(clampf(float(sim.stock["food"]) / maxf(1.0, food_demand(sim.hz.season_idx()) * 3.0), 0.0, 1.0)))
	if t == "council_ring": return value("order") * (1.0 - M.benefit(order_coverage()))
	if sd.has("cooks"): # (meals go further: food's value times the share of the people no cookhouse feeds yet)
		var fed := 0.0
		for tt in D.STRUCTURES:
			var ck = D.STRUCTURES[tt].get("cooks", null)
			if ck != null: fed += float(ck["hands"]) * float(ck["serves"]) * sim.built_of(tt).size()
		return value("food_now") * (1.0 - float(S["work"]["cook"]["hunger"])) * (1.0 - M.benefit(fed / n))
	if sd.has("ritual_mult") or sd.has("lore"): return value("spirit") * (1.0 - M.benefit(spirit_coverage()))
	if sd.has("wall") or sd.has("inside_def") or sd.get("lookout", false) or t == "weapon_rack": return value("safety") * (1.0 - M.benefit(safety_coverage()))
	if sd.has("effects"): # (a building that only lends an effect: the need each effect serves, by how much and how short it is)
		var ep := effect_price(sd["effects"])
		if ep >= 0.0: return ep
	return float(b["other"])

## The price of the effects a building lends while it stands (structures.json effects): over
## each effect whose stat serves a need (society.json build.effects.needs), the need's value
## times the effect's size (a mul's distance from 1; an add times add_gain of its stat) times how
## short the need is, 1 - B(need_coverage()). -1 when none of its stats serves a need.
func effect_price(effects: Array) -> float:
	var bx: Dictionary = S["build"]["effects"]
	var total := 0.0
	var any := false
	for e in effects:
		if not (e is Dictionary): continue
		var stat := str(e.get("stat", ""))
		if not bx["needs"].has(stat): continue
		any = true
		var need := str(bx["needs"][stat])
		var size := absf(float(e["mul"]) - 1.0) if e.has("mul") else absf(float(e.get("add", 0.0))) * float(bx["add_gain"].get(stat, 0.0))
		total += value(need) * size * (1.0 - M.benefit(need_coverage(need)))
	return total if any else -1.0

## How well a need (society.json impact) is covered now, 0..1: food today by the stores against
## a day's eating, food ahead by food security (the stores' look-ahead), health by the share of
## the people neither sick nor hurt, knowledge by the share of the methods known, and comfort,
## spirit, order and safety by their own coverage; any other need counts as half covered.
func need_coverage(need: String) -> float:
	var n: float = maxf(1.0, sim.living().size())
	match need:
		"food_now": return clampf(float(sim.stock["food"]) / maxf(1.0, food_demand(sim.hz.season_idx())), 0.0, 1.0)
		"food_horizon": return clampf(food_security(), 0.0, 1.0)
		"health":
			var ill := 0.0
			for u in sim.living():
				if u.sick > 0.0 or u.hp < u.max_hp: ill += 1.0
			return 1.0 - ill / n
		"knowledge": return clampf(float(sim.techs.size()) / maxf(1.0, D.TECHS.size()), 0.0, 1.0)
		"comfort": return comfort_coverage()
		"spirit": return spirit_coverage()
		"order": return order_coverage()
		"safety": return safety_coverage()
	return 0.5

# ------------------------------------------------------------------ wealth (model §10)
## The price of one unit of res now: a traded good's market price (households stage 4,
## `market`), else its base price.
func price_of(res: String) -> float:
	if market.has(res): return float(market[res])
	return base_price(res)

## The base price of one unit of res: the trade's (rules.json folk.trade.value), else
## wealth.prices.
func base_price(res: String) -> float:
	var tv: Dictionary = sim.RULES["folk"]["trade"]["value"]
	if tv.has(res): return float(tv[res])
	return float(S["wealth"]["prices"].get(res, 1.0))

## What the tribe wants of a traded good in store: a good that wears, its target (the
## makers' users, or everyone); comfort's good, what the level wants in use.
func market_demand(g: String) -> float:
	if g == str(S["comfort"]["good"]): return comfort_want()
	var tg: Dictionary = sim.steward_needs_targets()
	if tg.has(g): return float(tg[g]) # (food, wood, stone: the stocks the Steward keeps)
	if GOODS.has(g): return maxf(0.0, good_target(g) - owned_total(g)) # (what the households still want beyond what they own)
	return 0.0

## Prices that move with trade (§15.5, society.json market): each round a traded good's price
## moves by k a day times (wanted - in store) / max(in store, a tenth of the want); then the
## price level (the mean of price over base) is held at 1, so only relative prices move, each
## within clamp times its base. Scarce goods pay their makers more than plentiful ones.
func _trade_prices(dt: float) -> void:
	var mk: Dictionary = S["market"]
	for g in mk["goods"]:
		var want := market_demand(str(g))
		if want <= 0.0: continue
		var have := float(sim.stock.get(g, 0.0))
		var gap := clampf((want - have) / maxf(have, want * 0.1), -1.0, 1.0)
		var base := base_price(str(g))
		market[g] = float(market.get(g, base)) * (1.0 + float(mk["k"]) * gap * dt / D.DAY_LEN)
	# only relative prices mean anything (wants are full stores, so every price would climb): the
	# price level is held at 1, the mean of price over base price, and each kept within clamp
	var idx := 0.0
	for g in market: idx += float(market[g]) / base_price(str(g))
	if market.is_empty(): return
	idx /= float(market.size())
	for g in market:
		var base := base_price(str(g))
		market[g] = clampf(float(market[g]) / idx, base * float(mk["clamp"][0]), base * float(mk["clamp"][1]))

## What the tribe has: stores and goods at their prices, buildings at their cost, treasures, and
## knowledge (each known tech's cost times the share who know it).
func wealth() -> float:
	var W: Dictionary = S["wealth"]
	var v := 0.0
	for r in sim.stock: v += float(sim.stock[r]) * price_of(r)
	for s in sim.structures:
		if s.built and sim.ours(s):
			var sd: Dictionary = D.STRUCTURES.get(s.type, {})
			v += float(sd.get("wood", 0)) * float(W["building"]["wood"]) + float(sd.get("stone", 0)) * float(W["building"]["stone"])
	v += sim.folk.treasures.size() * float(W["treasure"])
	var n: float = maxf(1.0, sim.living().size())
	for t in D.TECHS:
		if sim.has_tech(t["id"]): v += float(t["cost"]) * float(W["knowledge"]) * minf(1.0, sim.evo.keepers(t["id"]).size() / n)
	return v

## What comes in a day per head, at the same prices (the measured income).
func output_per_head() -> float:
	var v := 0.0
	for r in income: v += float(income[r]) * price_of(r)
	return v / maxf(1.0, sim.living().size())

## For a game master: the last round's weights, the measured rates, the level.
## Per good the tribe can make: owned, in store, and how many lack it (own none of it).
func _goods_summary() -> Dictionary:
	var out := {}
	for g in GOODS:
		if not can_make(g): continue
		var all: bool = GOODS[g].get("for", "") == "all"
		var lack: int = sim.living().filter(func(u): return (all or u.role != "child") and float(sim.fam.of(u).goods.get(g, 0.0)) <= 0.0).size()
		out[g] = {"owned": owned_total(g), "store": float(sim.stock.get(g, 0.0)), "lack": lack}
	return out

func _purses_total() -> float:
	var t := 0.0
	for f in sim.fam.list:
		if sim.fam.alive(f): t += f.purse
	return t

func summary() -> Dictionary:
	return {"level": level(), "weights": last.duplicate(), "rates": rate.duplicate(), "income": income.duplicate(), "horizon_days": horizon().size(),
		"standard": standard(), "wealth": wealth(), "output_per_head": output_per_head(),
		"prices": market.duplicate(), "shortfalls": shortfalls().duplicate(), "marketplace": sim.mkt.summary(),
		"households": {"keep": keep_now(), "civic": civic_now(), "public_purse": public_purse, "purses": _purses_total(), "gini": gini(), "gini_per_head": gini_per_head(), "families": sim.fam.households().size(), "wage": wage(),
			"homes_owned": sim.structures.filter(func(x): return x.household >= 0 and x.built and sim.ours(x)).size(), "goods": _goods_summary(), "apprentices": patrons.size(), "standing": _standing_counts()},
		"coverage": {"comfort": comfort_coverage(), "spirit": spirit_coverage(), "order": order_coverage(), "safety": safety_coverage(), "tools": coverage_of("tools"), "cloth": coverage_of("cloth")},
		"food_security": food_security(), "walk_share": walk_share(), "trend": trend_summary()}
