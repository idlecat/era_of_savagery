## Deterministic real-time simulation layer. No LLM calls, no rendering.
extends RefCounted

const D = preload("res://scripts/data.gd")
const E = preload("res://scripts/entities.gd")
const ContractSystem = preload("res://scripts/contract_system.gd")
const Evolution = preload("res://scripts/evolution.gd")
const Hazards = preload("res://scripts/hazards.gd")
const Rivals = preload("res://scripts/rivals.gd")
const Legacy = preload("res://scripts/legacy.gd")
const Nature = preload("res://scripts/nature.gd")
const Folk = preload("res://scripts/folk.gd")
const Improve = preload("res://scripts/improve.gd")
const Ranks = preload("res://scripts/ranks.gd")
const Careers = preload("res://scripts/careers.gd")
const Society = preload("res://scripts/society.gd")
const Policy = preload("res://scripts/policy.gd")
const Crisis = preload("res://scripts/crisis.gd")
const Director = preload("res://scripts/director.gd")
const Names = preload("res://scripts/names.gd")
const Lands = preload("res://scripts/lands.gd")
const Roads = preload("res://scripts/roads.gd")
const Bridges = preload("res://scripts/bridges.gd")
const Marketplace = preload("res://scripts/marketplace.gd")
const Walls = preload("res://scripts/walls.gd")
const Story = preload("res://scripts/story.gd")
const Inventions = preload("res://scripts/inventions.gd")
const Culture = preload("res://scripts/culture.gd")
const Reactions = preload("res://scripts/reactions.gd")
const Hunt = preload("res://scripts/hunt.gd")
const Danger = preload("res://scripts/danger.gd")
const Gossip = preload("res://scripts/gossip.gd")
const Threat = preload("res://scripts/threat.gd")
const Warfare = preload("res://scripts/warfare.gd")
const Battle = preload("res://scripts/battle.gd")
const Weigh = preload("res://scripts/weigh.gd")
const Arms = preload("res://scripts/arms.gd")
const Life = preload("res://scripts/life.gd")
const Families = preload("res://scripts/families.gd")
const Autopilot = preload("res://scripts/autopilot.gd")
const Challenges = preload("res://scripts/challenges.gd")
const Scenarios = preload("res://scripts/scenarios.gd")
const Turn = preload("res://scripts/turn/turn.gd")
const Needs = preload("res://scripts/turn/needs.gd")

signal contract_interrupted(contract)
signal event_fired(event_id)
signal contract_finished(contract)
signal log_added()
signal alert_raised(alert)
signal envoy_arrived(unit, clan_id)
signal advice_wanted(ctx) # improve.gd asks which improvement to build; answer: improve.choose()
signal happened(id) # weather and nature, the ids of `after` conditions (culture.on_event)
signal sound_cue(id, at) # the story action "sound" (audio.gd plays it)
signal crisis_started(crisis) # emergency mode begins (crisis.gd): the HUD shows the orders
signal crisis_ended(crisis)
signal feat_added(feat) # one of the tribe's firsts (inv.feat): the HUD celebrates it
signal spoke(unit, text) # someone says something (a speech mark over their head, life.gd)
signal battle_started(info) # a battle is joined (battle.gd): {id, at}
signal battle_moment(moment) # something that turns a battle: {t, kind, battle, at, ...} (battle.gd)
signal battle_ended(report) # a battle is over: battle.report()

var next_id := 1
var time := 0.0
var paused := false
var speed := 1.0
var stock := {"food": 45.0, "wood": 35.0, "lore": 0.0, "stone": 0.0, "herbs": 0.0, "copper": 0.0, "tin": 0.0, "goods": 0.0, "tools": 0.0, "hides": 0.0, "cloth": 0.0, "pots": 0.0, "fibre": 0.0}
var known_finds := {} # find id -> day discovered
var find_loads := {} # find id -> loads stored so far (a find's `risk`: the tribe learns which are safe)
var find_t := 0.0
var smelter_day := 0
var devotion := 0.0
var units: Array = []
var nodes: Array = []
var predators: Array = []
var structures: Array = []
var popups: Array = [] # {pos, text, color, t, life, big}
var log_lines: Array = [] # {day, text, kind}
var techs := {}
var vice := {"steward": -1, "warchief": -1}
var offices_lost := {} # role -> {"id", "day"}: the holder died or left and nobody has the seat yet (the succession dilemma's state)
var steward_policy := "balanced"
var flags := {}
var llm_calls := 0
var ticks_since_llm := 0
var night_amt := 0.0
var flood_fx := 0.0
var birth_timer := 0.0
var vice_timer := 0.0
var guardian = null
var night_alarm := false # something stirs in the dark: the sleepers are up
var alarm_until := -1.0
var was_rest_time := false
var bury_t := 0.0
var resettle_t := 4.0
var fuel_warn_day := -1
var merged := {} # "x,y" of an outpost grown into another settlement -> where that one is (merge_settlements)
var merge_t := 0.0
var places := {} # "x,y" of a settlement -> {"name": its own name ("" until it has one), "tier": tier id, "day": since}
var tier_t := 0.0
var rot_warn_day := 0
var oxen := 0 # the tribe's pack oxen, kept in Aurochs Pens
var ox_care := 100.0 # 0 = neglected: they won't carry, and wander off
var ox_hunger := 0.0 # seconds the herd has gone without food
var ox_neglect := 0.0 # seconds of neglect
var herd_t := 0.0
var last_herd_day := 0
var pending_event := ""
var last_posed_t := -1e9 # when the last dilemma paused the game (rules.json dilemmas min_gap_hours)
var scripted_ambush := true
# ---- exploration (fog of war) ----
var fog_enabled := true
var fog_w := 0
var fog_h := 0
var explored := PackedByteArray() # 1 = ever seen
var visible := PackedByteArray()  # 1 = seen right now
var fog_t := 0.0
var explored_cells := 0
var land_cells := 1
var landmarks: Array = [] # copies of D.LANDMARKS + {"found": bool}
var contracts: ContractSystem
## Everyday rules (eating, storage, births, herds, burials, beds): config/rules.json.
var RULES: Dictionary = preload("res://scripts/config.gd").load_cfg("rules")
var evo: Evolution
var hz: Hazards
var nat: Nature
var folk: Folk
var challenges: Challenges
var ranks: Ranks # ranks earned by deeds: trials gate the levels past routine work (ranks.gd)
var careers: Careers # trades people come to live by as the tribe develops (careers.gd)
var soc: Society # the society model: the Steward's allocation by the model's weights (society.gd)
var improve: Improve # the village lays out improvements itself (improve.gd)
var policy: Policy # the Council's standing policies (policy.gd)
var crisis: Crisis # emergency mode: the chieftain's direct command in a crisis (crisis.gd)
var director: Director # paces the hardships (director.gd)
var roads: Roads # trails that emerge from feet, and the roads the tribe builds (roads.gd)
var bridges: Bridges # bridges across the rivers, and where one would save the most walking (bridges.gd)
var mkt: Marketplace # the marketplace: trade between households, its turnover, and the market's stalls (marketplace.gd)
var walls: Walls # walls of any shape that block everyone but at their gates (walls.gd)
## The turn's parallel phases (turn/turn.gd, docs/turn_model.md): threads, not game state,
## so a _cache (not saved). `set_threads()` for a test or the command line.
var _cache_turn: Turn
## The runner of the turn's parallel phases (turn/turn.gd): for a rule that hands a kernel
## its work (life.gd's bonds), and for set_threads().
func turn() -> Turn: return _cache_turn
var story: Story # the scenario's scripted events (none on a random map)
var inv: Inventions # everyday inventions and the tribe's achievements
var cult: Culture # the culture's events, tales and legendary people (culture.gd)
var react: Reactions # how people respond to quakes, fires, the hurt... (reactions.gd)
var hunt: Hunt # how a band fights a dangerous beast: muster, charge together, ring it (hunt.gd)
var danger: Danger # remembered danger: where beasts and raiders struck, weighed, priced and hunted down (danger.gd)
var gossip: Gossip # what each family knows, and how news and ideas pass between people who meet (gossip.gd)
var threat: Threat # how many hands a threat needs and which ones meet it (threat.gd)
var war: Warfare # how a raid is fought on both sides: the war band's operation and our muster (warfare.gd)
var battle: Battle # how a fight goes once the sides meet: sides, groups, cohesion, morale, rout and rally (battle.gd)
var weigh: Weigh # the cost, risk and outcome of an errand, weighed before going (weigh.gd)
var arms: Arms # weapons, who carries which, and weapon mastery (arms.gd)
var fam: Families # the families: who owns the purses, goods and homes (families.gd, docs/families.md)
var auto: Autopilot # the fully automated mode: nothing waits for a person (autopilot.gd)
var life: Life # meals, idle acts, bonds, spirits and weariness, speech (life.gd)
var cause_hint := "" # how the next death happened (lightning, fire...), set around hurt_unit
var rivals: Rivals
var legacy: Legacy
var alerts: Array = [] # {text, pos, level, t}
# ---- worn paths: foot traffic slowly wears trails into the grass ----
const WEAR_CELL := 30.0
var wear_w := 0
var wear_h := 0
var wear := PackedFloat32Array()
var wear_t := 0.0
var _cache_sight_sources := PackedVector3Array()
var _cache_building_cells := PackedInt32Array()
var _cache_sight := {} # (reveal_fixed: a building's place and sight -> the fog cells it sees)
var _cache_worn := PackedInt32Array() # the wear cells feet have touched or a trail lies on: the once-a-second passes visit only these, not the whole grid
var _cache_worn_at := PackedByteArray() # (1 for a cell in _cache_worn; empty: counted afresh at the next use)

## The wear cells ever walked on or under a trail: the only ones whose wear fades or where a
## trail may emerge or fade (roads.update()). Made afresh from the grid when it is out of
## date (a new game, a load, wear_changed()), then kept as feet touch new cells.
func worn_cells() -> PackedInt32Array:
	if _cache_worn_at.size() != wear.size():
		_cache_worn = PackedInt32Array()
		_cache_worn_at.resize(wear.size())
		_cache_worn_at.fill(0)
		var lv: PackedByteArray = roads.level
		for k in wear.size():
			if wear[k] > 0.0 or (k < lv.size() and lv[k] == 1):
				_cache_worn_at[k] = 1
				_cache_worn.append(k)
	return _cache_worn

## Call after writing `wear` or `roads.level` by hand (a test, a game master): the worn cells
## are counted afresh.
func wear_changed() -> void: _cache_worn_at = PackedByteArray()

func _init() -> void:
	contracts = ContractSystem.new(self)
	evo = Evolution.new(self)
	hz = Hazards.new(self)
	nat = Nature.new(self)
	folk = Folk.new(self)
	challenges = Challenges.new(self)
	improve = Improve.new(self)
	ranks = Ranks.new(self)
	careers = Careers.new(self)
	soc = Society.new(self)
	policy = Policy.new(self)
	crisis = Crisis.new(self)
	director = Director.new(self)
	roads = Roads.new(self)
	bridges = Bridges.new(self)
	mkt = Marketplace.new(self)
	walls = Walls.new(self)
	_cache_turn = Turn.new()
	_cache_turn.sim = self
	Names.install() # (built names are translation keys: a loaded game needs them too)
	story = Story.new(self)
	inv = Inventions.new(self)
	cult = Culture.new(self)
	react = Reactions.new(self)
	hunt = Hunt.new(self)
	danger = Danger.new(self)
	gossip = Gossip.new(self)
	threat = Threat.new(self)
	war = Warfare.new(self)
	battle = Battle.new(self)
	weigh = Weigh.new(self)
	arms = Arms.new(self)
	life = Life.new(self)
	fam = Families.new(self)
	auto = Autopilot.new(self)
	rivals = Rivals.new(self)
	legacy = Legacy.new(self)

## Let go of this world (on Restart or Load): the sub-systems point back at the sim, a
## cycle that would otherwise keep the whole old game in memory. The sim is unusable after.
## Called by save_game.decode_into() once a saved game is read in: the lookups that aren't
## saved and don't notice the change by themselves are made afresh.
func loaded(legacy := {}) -> void:
	for r in D.RESOURCES: # (a resource added since the save was made: none in store)
		if not stock.has(r): stock[r] = 0.0
	wear_changed()
	fam.loaded()
	if not legacy.is_empty(): fam.convert_old(legacy) # (a save from before families)
	fam.ensure()
	bridges.sync() # (D.BRIDGES is the map's: laid again from the bridges that stand)

func dispose() -> void:
	if _cache_turn: _cache_turn.stop() # (the worker threads first: they hold the runner)
	E.Unit.dirty.clear() # (the people whose jobs changed: they would keep this world alive)
	E.Unit.overflow = true
	for prop in get_property_list():
		var v = get(prop["name"])
		if v is Object and v != self and "sim" in v: v.set("sim", null)
	for a in [units, nodes, predators, structures, popups, log_lines, alerts, landmarks]: a.clear()

func uid() -> int:
	next_id += 1
	# the live list of nodes is rebuilt after any new id, as it was when the tables of nodes
	# were made with every id: a tree's kind change (felled, burnt) is seen by the regrowth
	# at once, and a new node is in it the next tick.
	_cache_live_t = 0.0
	return next_id

# ------------------------------------------------------------------ setup
func new_game() -> void:
	if not D.is_ready(): Scenarios.apply() # (tests and tools that don't pick a map)
	add_structure("bonfire", D.VILLAGE, true)
	for h in D.HOME.get("huts", []): add_structure("hut", h, true)
	for f in D.HOME.get("forests", []): _forest(f[0], f[1], f[2])
	for b in D.HOME.get("bushes", []):
		var n := add_node("bush", "food", b, 30)
		n.regrow = 0.1
	_wilds()
	_boulders()
	_place_finds()
	for def in D.RIVALS: # clear the rival villages' grounds
		nodes = nodes.filter(func(n): return n.pos.distance_to(def["pos"]) > 230)
	rivals.setup()
	wear_w = ceili(D.W / WEAR_CELL)
	wear_h = ceili(D.H / WEAR_CELL)
	roads.setup()
	bridges.sync() # (none yet: a bridge of the last game is gone from the map)
	wear.resize(wear_w * wear_h)
	wear.fill(0.0)
	var herd := herd_sizes(70.0 * D.area_k() * Lands.num(D.LAND, "herds")) # herds in proportion to each stretch of land (and to how open it is)
	for r in herd:
		for i in herd[r]: spawn_deer(r, false)

	var count: int = D.TRIBE.size()
	for i in count:
		var a := float(i) / count * TAU
		units.append(make_unit(D.TRIBE[i], D.VILLAGE + Vector2(cos(a) * 70, sin(a) * 55)))
	for nm in D.CHILDREN: # the tribe's youngest
		var kid: E.Unit = folk.make_child(nm, null)
		kid.born_t = -D.DAY_LEN * randf_range(0.5, 1.5)
		units.append(kid)
	cult.setup() # (a random tribe may be led by the culture's founders)
	fam.ensure() # (each of them founds a family)
	life.setup() # (the first friendships and feuds)
	_start_jobs()
	soc.public_purse = soc.cost_value(stock) # (the commons' claim at the start: the stores the tribe holds in common)
	story.setup(D.SCRIPT)
	for line in D.MAP.get("intro", []): add_log(tr(line), "story")
	add_log(tr("Beyond the firelight the land is unknown. Send a scout (X) to explore it."), "story")
	_fog_init()
	fog_update()
	if opening: remember_find()
	_remember_heritage()

## E2: the chronicle before this one is remembered (sim.heritage, from main.gd): the old
## camp of that people stands as a landmark somewhere on our side of the water, the elders
## tell of them, and a clan they joined remembers the kinship (legacy.json "heritage").
func _remember_heritage() -> void:
	if heritage.is_empty() or str(heritage.get("hero", "")) == "": return
	var H: Dictionary = legacy.C["heritage"]
	var hero: String = tr(str(heritage["hero"]))
	var at := Vector2.INF
	for k in 60:
		var p: Vector2 = D.VILLAGE + Vector2.from_angle(randf() * TAU) * preload("res://scripts/config.gd").rand_in(H["dist"])
		if p.x > 150 and p.y > 150 and p.x < D.W - 150 and p.y < D.H - 150 and D.home_side(p) and not D.is_water(p) and D.river_dist(p) > 200.0:
			at = p
			break
	if at != Vector2.INF:
		var L: Dictionary = H["landmark"]
		landmarks.append({"id": "old_fire", "kind": str(L["kind"]), "name": tr(L["name"]) % hero, "pos": at, "found": false,
			"text": tr(L["text"]) % hero, "reward": L["reward"].duplicate(), "devotion": float(L.get("devotion", 0.0))})
	var end := str(heritage.get("ending", ""))
	var clan := str(heritage.get("clan", ""))
	if end == "merged" and rivals.clans.has(clan):
		var c: Dictionary = rivals.clans[clan]
		c["relation"] = clampf(float(c["relation"]) + float(H["kin_relation"]), -100.0, 100.0)
		rivals.note(clan, "kin", [hero])
		add_log(tr(H["intro"]["merged"]) % [hero, tr(c["name"])], "story")
	else: add_log(tr(H["intro"].get(end, H["intro"]["defeat"])) % hero, "story")

# ------------------------------------------------------------ the opening (make_it_fun D1/D2)
var storyteller := true # the optional storyteller layer is on (set_storyteller(); vision_plan 0.5)
var opening := true # the opening's remembered find and first-day fever (tests switch it off)
var heritage := {} # the chronicle before this one (main.gd, from user://): legacy.heritage()
var hearth_t := 0.0 # (longhouse bonds, every 2 s)
var rumoured := {} # find id -> who remembers it: known of, not yet found (discovery.json "remembered")

## D1: an elder remembers a find from long ago (discovery.json "remembered": the first of
## "prefer" that grows on this map). It is rumoured: noticed chance_mult times as easily, and
## a search for its group goes where it grows. A game master may call it with an id.
func remember_find(id := "") -> String:
	var R: Dictionary = DISC.get("remembered", {})
	if id == "":
		for f in R.get("prefer", []):
			if D.FINDS.has(f) and not knows_find(f) and nodes.any(func(n): return n.kind == f):
				id = f
				break
	if id == "" or not D.FINDS.has(id) or knows_find(id): return ""
	var elder := best_unit("lore", false)
	rumoured[id] = elder.id if elder else -1
	var fd: Dictionary = D.FINDS[id]
	add_log(tr(R["log"]) % [tr(elder.name) if elder else tr("The elders"), tr(fd["name"]), tr(fd["desc"]), tr(R["grows"].get(fd.get("where", ""), "nearby"))], "story", [elder] if elder else [])
	return id

## The remembered find's group ("" if none is rumoured).
func rumoured_group() -> String:
	for id in rumoured: return str(D.FINDS[id].get("group", ""))
	return ""

## The kind of seek place (contracts.seek_places) where a rumoured find of this group grows ("" if none).
func rumoured_place(group: String) -> String:
	for id in rumoured:
		if str(D.FINDS[id].get("group", "")) == group:
			var w := str(D.FINDS[id].get("where", ""))
			return str(DISC["remembered"]["place"].get(w, w))
	return ""

## D2: on the first day someone falls ill with a fever (not the elder, nor a leader), and the
## "first_day" dilemma asks what to do; the elder's remembered remedy is one answer.
func _first_day() -> void:
	var elder_id: int = rumoured.values()[0] if not rumoured.is_empty() else -1
	var cands: Array = living().filter(func(u): return u.role == "" and u.id != elder_id and u.title == "")
	if cands.is_empty(): return
	var u: E.Unit = cands[cands.size() / 2]
	u.sick = 1.0
	flags["first_day_sick"] = u.id
	_fire_event("first_day")

## The first morning's work: as the scenario says, or one mystic at the fire, two
## foragers after food and someone on wood.
func _start_jobs() -> void:
	var jobs: Array = D.START_JOBS
	if jobs.is_empty():
		var adults: Array = living().filter(func(u): return u.role == "")
		var mystic = adults.filter(func(u): return u.has_trait("devout")).front() if adults.any(func(u): return u.has_trait("devout")) else null
		if mystic: jobs.append({"who": mystic.name, "job": "ritual"})
		var rest: Array = adults.filter(func(u): return u != mystic)
		rest.sort_custom(func(a, b): return a.lv("forage") > b.lv("forage"))
		for u in rest.slice(0, 2): jobs.append({"who": u.name, "job": "food"})
		rest = rest.slice(2)
		rest.sort_custom(func(a, b): return a.lv("craft") > b.lv("craft"))
		if not rest.is_empty(): jobs.append({"who": rest[0].name, "job": "wood"})
	for j in jobs:
		var u: E.Unit = unit_by_name(j["who"])
		if u == null: continue
		if j["job"] == "ritual": assign_ritual(u, D.VILLAGE + Vector2(30, -20))
		else: assign_gather(u, j["job"])

## How many deer each stretch of land carries, in proportion to its size.
func herd_sizes(total: float) -> Dictionary:
	var cells := 0
	for r in D.REGIONS:
		if D.REGIONS[r] >= 60: cells += D.REGIONS[r]
	var out := {}
	for r in D.REGIONS:
		if D.REGIONS[r] >= 60: out[r] = roundi(total * D.REGIONS[r] / maxf(1.0, cells))
	return out

## Outer wilderness of the big map: random forests and berry patches away from the home area,
## plus the landmarks (and the tiger dens) hidden in the fog.
func _wilds() -> void:
	var home := Rect2(D.VILLAGE - Vector2(700, 600), Vector2(1700, 1200))
	var placed := 0
	var tries := 0
	# how wooded the land is (config/lands.json): forests keep to the wet ground of a woodland
	# map (and near rivers), so woods gather into woodlands with open meadows between
	var wd: Dictionary = D.LAND.get("woods", {})
	var follow := float(wd.get("follow", 0.0))
	var river_k := float(wd.get("river", 1.0))
	var tr_: Array = wd.get("trees", [10, 24])
	var sp: Array = wd.get("spread", [110, 200])
	var wet := FastNoiseLite.new()
	wet.seed = int(D.MAP.get("seed", 0)) + 501
	wet.frequency = 0.0009 / sqrt(maxf(0.3, D.area_k()))
	var n_forests := roundi(80 * D.area_k() * float(wd.get("count", 1.0)))
	while placed < n_forests and tries < n_forests * 15:
		tries += 1
		var c := Vector2(randf_range(120, D.W - 120), randf_range(120, D.H - 120))
		if home.has_point(c) or D.river_dist(c) < 220: continue
		var near_lm := false
		for lm in D.LANDMARKS:
			if c.distance_to(lm["pos"]) < 230: near_lm = true
		if near_lm: continue
		if follow > 0.0: # (on parkland, follow 0: forests fall anywhere, as they always have)
			var w := wet.get_noise_2dv(c) * 0.5 + 0.5 + (river_k - 1.0) * 0.25 * clampf(1.0 - D.river_dist(c) / 700.0, 0.0, 1.0)
			if randf() > lerpf(1.0, smoothstep(0.42, 0.72, w), follow): continue
		_forest(c, randi_range(int(tr_[0]), int(tr_[1])), randf_range(float(sp[0]), float(sp[1])))
		placed += 1
	for i in roundi(24 * D.area_k() * Lands.num(D.LAND, "bushes")):
		var c := Vector2(randf_range(150, D.W - 150), randf_range(150, D.H - 150))
		if home.has_point(c) or D.river_dist(c) < 160: continue
		for k in 3:
			var n := add_node("bush", "food", c + Vector2(randf_range(-50, 50), randf_range(-40, 40)), 30)
			n.regrow = 0.1
	for def in D.LANDMARKS:
		var lm: Dictionary = def.duplicate(true)
		lm["found"] = false
		landmarks.append(lm)
		if lm["kind"] == "grove":
			for k in 6:
				var n := add_node("bush", "food", lm["pos"] + Vector2.from_angle(k * TAU / 6) * 60, 40)
				n.regrow = 0.14
		for k in int(lm.get("den", 0)):
			var pr := spawn_predator(lm["pos"] + Vector2(randf_range(-60, 60), randf_range(-40, 40)))
			pr.den = lm["pos"]

## Stone outcrops: only quarryable once the tribe knows Polished Stone Tools.
func _boulders() -> void:
	var spots: Array = [D.VILLAGE + Vector2(-330, 260), D.VILLAGE + Vector2(260, -300)]
	for lm in D.LANDMARKS:
		if lm["kind"] in ["flint", "peak", "stones"]: spots.append(lm["pos"] + Vector2(120, 90))
	for i in roundi(40 * D.area_k()):
		spots.append(Vector2(randf_range(150, D.W - 150), randf_range(150, D.H - 150)))
	for c in spots:
		if D.river_dist(c) < 150 or c.distance_to(D.VILLAGE) < 220: continue
		for k in 3:
			var p: Vector2 = c + Vector2(randf_range(-45, 45), randf_range(-35, 35))
			add_node("boulder", "stone", p, 40)

func add_node(kind: String, res: String, p: Vector2, amount: float) -> E.ResNode:
	var n := E.ResNode.new()
	n.id = uid(); n.kind = kind; n.res = res; n.pos = p; n.amount = amount; n.max_amount = amount
	nodes.append(n)
	_cache_nodes_rev += 1
	# keep the id/resource tables exact without a reindex: a herd arriving adds many nodes at
	# once, and a full _index_nodes() per one was O(nodes) each time (as for a node gone)
	if _cache_nodes_key.size() == 3 and is_same(_cache_nodes_key[0], nodes) and _cache_nodes_key[1] == nodes.size() - 1 \
			and _cache_nodes_key[2] == _cache_nodes_rev - 1:
		_cache_nodes[n.id] = n
		if not _cache_by_res.has(n.res): _cache_by_res[n.res] = []
		_cache_by_res[n.res].append(n)
		_cache_nodes_key[1] = nodes.size()
		_cache_nodes_key[2] = _cache_nodes_rev
		_cache_live_t = 0.0 # (the live list takes it next update, as a full reindex did)
	return n

func _forest(c: Vector2, count: int, spread: float) -> void:
	for i in count:
		var a := randf() * TAU
		var r := sqrt(randf()) * spread
		var p := Vector2(clampf(c.x + cos(a) * r, 20, D.W - 20), clampf(c.y + sin(a) * r * 0.8, 20, D.H - 20))
		if D.river_dist(p) < D.RIVER_HALF + 20: continue
		if p.distance_to(D.VILLAGE) < 190 or D.SITES.any(func(s): return p.distance_to(s) < 130): continue
		var blocked := false
		for lm in D.LANDMARKS:
			if p.distance_to(lm["pos"]) < 90: blocked = true
		if blocked: continue
		var n := add_node("tree", "wood", p, 30)
		n.sz = randf_range(0.8, 1.25)

## A deer on the given stretch of land (-1: any); from_edge: wandering in from the map edge.
func spawn_deer(region: int, from_edge: bool) -> void:
	var p := Vector2.ZERO
	for k in 40:
		if from_edge:
			var e := randi() % 4
			var u := randf()
			p = [Vector2(randf_range(30, 120), u * D.H), Vector2(D.W - randf_range(30, 120), u * D.H), Vector2(u * D.W, randf_range(30, 120)), Vector2(u * D.W, D.H - randf_range(30, 120))][e]
		else:
			p = Vector2(randf_range(80, D.W - 80), randf_range(60, D.H - 60))
		p = Vector2(clampf(p.x, 30, D.W - 30), clampf(p.y, 60, D.H - 60))
		if not D.in_river(p) and (region < 0 or D.region_at(p) == region) and p.distance_to(D.VILLAGE) > 220: break
	var n := add_node("deer", "food", p, 25)
	n.bank = D.region_at(p)

func make_unit(def: Dictionary, p: Vector2) -> E.Unit:
	var u := E.Unit.new()
	u.id = uid()
	u.name = def["name"]; u.epithet = def.get("epithet", ""); u.traits = def["traits"].duplicate()
	var col: Variant = def.get("color", Color(0.7, 0.7, 0.7))
	u.color = Color(col) if col is String else col
	u.pos = p; u.home = D.VILLAGE
	u.max_hp = def["hp"]; u.hp = u.max_hp; u.hunger = randf_range(65, 90)
	u.atk = def["atk"]; u.def = def["def"]; u.spd = def["spd"]
	for s in D.SKILLS:
		u.skills[s] = {"lv": int(def["skills"].get(s, 0)), "xp": 0.0}
	for m in def.get("memory", []):
		u.memory.append(m.duplicate())
	u.wander_t = randf_range(0, 4)
	u.hero = def.get("hero", false)
	arms.init_unit(u)
	return u

func add_structure(type: String, p: Vector2, built := false, owner := "village", paid := false) -> E.Structure:
	structs_changed() # (the buildings change: built_of() and near_warmth() look again)
	var s := E.Structure.new()
	s.id = uid(); s.type = type; s.pos = p; s.built = built
	s.work = D.STRUCTURES[type]["work"]; s.progress = s.work if built else 0.0
	s.paid = built or paid; s.owner = owner
	structures.append(s)
	return s

# ------------------------------------------------------------------ helpers
## AoE-style alert: a banner the player can click to look at the danger.
func alert(text: String, pos: Vector2, level := "info", who: Array = []) -> void:
	var a := {"text": text, "pos": pos, "level": level, "t": time}
	alerts.append(a)
	if alerts.size() > 20: alerts.pop_front()
	add_log(text, {"danger": "danger", "warn": "story"}.get(level, "info"), who)
	alert_raised.emit(a)

## `who`: the people the line is about. The chronicle turns their names (as written now,
## in the current language) into links that select them.
func add_log(text: String, kind := "info", who: Array = []) -> void:
	var names: Array = []
	for u in who:
		if u != null: names.append({"id": u.id, "name": tr(u.name)})
	log_lines.push_front({"day": day(), "text": text, "kind": kind, "who": names})
	if log_lines.size() > 80: log_lines.pop_back()
	log_added.emit()

func popup(p: Vector2, text: String, color := Color("#ffe08a"), big := false) -> void:
	popups.append({"pos": p, "text": text, "color": color, "t": 0.0, "life": 2.6 if big else 1.6, "big": big})

func day() -> int: return int(time / D.DAY_LEN) + 1
func day_frac() -> float: return fmod(time, D.DAY_LEN) / D.DAY_LEN
## The [from, to] of a part of the day (rules.json "day": dusk, night, dark, dawn, morning).
func day_part(name: String) -> Array: return RULES["day"][name]
## Whether it is now that part of the day (a part may wrap past midnight, like [0.96, 0.2]).
func is_day_part(name: String) -> bool:
	var w := day_part(name)
	var f := day_frac()
	return (f >= float(w[0]) and f < float(w[1])) if float(w[0]) <= float(w[1]) else (f >= float(w[0]) or f < float(w[1]))
func has_tech(t: String) -> bool: return techs.has(t)
## Whether a method the tribe knows opens the capability `cap` (config/techs.json `opens`):
## the rules ask for what they need (stone-working, fire-making...), not for a method by name.
func can(cap: String) -> bool:
	for t in D.TECHS:
		if techs.has(t["id"]) and cap in t.get("opens", []): return true
	return false
## Bronze arms the tribe only while a smelter stands and has copper and tin to work.
func has_bronze() -> bool: return can("bronze") and struct_exists("smelter") and stock["copper"] >= 1 and stock["tin"] >= 1 and ranks.tribe_can("fine_craft")
func knows_find(id: String) -> bool: return known_finds.has(id)
func struct_exists(type: String) -> bool: return not built_of(type).is_empty() # (the per-tick index: asked per blow through has_bronze())
## The people alive, in the order of `units` (the dead stay in `units`). Within a tick the list
## is made once and shared (dozens of rules ask for it every tick, and a town has a thousand
## people): read it, don't change it. It is made again the moment someone dies or leaves
## (_cache_gone), when someone is born, and on every tick outside a tick() (tests, the HUD).
var _cache_living: Array = []
var _cache_living_key: Array = [] # [tick, units.size(), _cache_gone] when the list was made
var _cache_gone := 0 # how many people have died or left so far
func living() -> Array:
	if _lists_hold() and not _cache_living_key.is_empty() and _cache_living_key[0] == _cache_serial and _cache_living_key[1] == units.size() and _cache_living_key[2] == _cache_gone:
		return _cache_living
	var out: Array = []
	for u in units:
		if not u.dead: out.append(u)
	if _lists_hold():
		_cache_living = out
		_cache_living_key = [_cache_serial, units.size(), _cache_gone]
	return out

## Level of detail (rules.json lod): people out of danger are updated every `every`-th tick
## with that many times the step; those in a fight, fleeing, reacting, in an emergency or
## lately hurt are updated every tick. lod_on = false (tests that count ticks) runs everyone every tick.
var lod_on := true
var _cache_tick_n := 0
var _cache_hot_t := -1
var _cache_hot_secs := 0.0
func hot(u: E.Unit) -> bool:
	if u.dead: return false
	var j := u.job
	if j.get("type", "") == "attack" or j.get("flee", false) or j.get("react", false) or j.get("crisis", false): return true
	if _cache_hot_t != _cache_serial or not _cache_in_tick: # (the config read once a tick: asked for everyone, every tick)
		_cache_hot_t = _cache_serial if _cache_in_tick else -1
		_cache_hot_secs = float(RULES["lod"]["hot_secs"])
	return time - u.last_hit_t < _cache_hot_secs

# A spatial grid of the living, rebuilt at most once per tick (lazily, when someone asks):
# "who is near" without looking at everyone. Not saved (a _cache), it rebuilds itself.
const GRID := 128.0
var _cache_grid := {}
var _cache_grid_t := -1.0

func _grid() -> Dictionary:
	if _cache_grid_t != time or not _lists_hold(): # (outside a tick or a hold people may have been moved by hand: look again)
		_cache_grid_t = time
		_cache_grid = {}
		for u in units:
			if u.dead: continue
			var k := Vector2i(floori(u.pos.x / GRID), floori(u.pos.y / GRID))
			if _cache_grid.has(k): _cache_grid[k].append(u)
			else: _cache_grid[k] = [u]
	return _cache_grid

## The living within `r` of `p` (positions as of this tick's start), from the grid.
func units_near(p: Vector2, r: float) -> Array:
	var g := _grid()
	var out: Array = []
	var r2 := r * r
	var x0 := floori((p.x - r) / GRID)
	var x1 := floori((p.x + r) / GRID)
	var y0 := floori((p.y - r) / GRID)
	var y1 := floori((p.y + r) / GRID)
	for x in range(x0, x1 + 1):
		for y in range(y0, y1 + 1):
			for u in g.get(Vector2i(x, y), []):
				if not u.dead and u.pos.distance_squared_to(p) <= r2: out.append(u)
	return out

## The spatial grid of the living behind units_near() (cell -> the living in it, in units
## order; cells of GRID; positions as of the tick's start), read-only: for a rule that scans
## it itself to spare a callback per person (life.gd's bonds), in the same order.
func units_grid() -> Dictionary: return _grid()

## The first `limit` living within `r` of `p` for whom `ok` is true, scanned in the grid's
## order (a rule that only needs a few neighbours can stop early instead of listing them all).
func units_near_where(p: Vector2, r: float, ok: Callable, limit: int) -> Array:
	var g := _grid()
	var out: Array = []
	if limit <= 0: return out
	var r2 := r * r
	var x0 := floori((p.x - r) / GRID)
	var x1 := floori((p.x + r) / GRID)
	var y0 := floori((p.y - r) / GRID)
	var y1 := floori((p.y + r) / GRID)
	for x in range(x0, x1 + 1):
		for y in range(y0, y1 + 1):
			for u in g.get(Vector2i(x, y), []):
				if u.dead or u.pos.distance_squared_to(p) > r2 or not ok.call(u): continue
				out.append(u)
				if out.size() >= limit: return out
	return out

## A person by id, through a lookup table (people are only ever added: the dead stay in `units`).
var _cache_units := {}
var _cache_units_key: Array = [] # [the units array, its size] when the table was made
func unit_by_id(id: int) -> E.Unit:
	if id < 0: return null
	if _cache_units_key.size() != 2 or not is_same(_cache_units_key[0], units) or _cache_units_key[1] != units.size():
		_cache_units.clear()
		for u in units: _cache_units[u.id] = u
		_cache_units_key = [units, units.size()]
	return _cache_units.get(id)
func unit_by_name(n: String) -> E.Unit:
	for u in units:
		if u.name == n: return u
	return null
## A building by id, through a lookup table (fields, huts and fires are looked up by the id a
## job holds, and a town has hundreds of them). Rebuilt whenever the buildings change.
var _cache_structs := {}
var _cache_structs_key: Array = [] # [the structures array, its size, _cache_structs_n] when the table was made
func struct_by_id(id: int) -> E.Structure:
	if id < 0: return null
	if _cache_structs_key.size() != 3 or not is_same(_cache_structs_key[0], structures) or _cache_structs_key[1] != structures.size() or _cache_structs_key[2] != _cache_structs_n:
		_cache_structs.clear()
		for s in structures: _cache_structs[s.id] = s
		_cache_structs_key = [structures, structures.size(), _cache_structs_n]
	return _cache_structs.get(id)
## Resource nodes by id and by resource: lookup tables rebuilt whenever the list of nodes
## changes (a node added or removed, or a loaded game's list). With thousands of trees in a
## deep forest, scanning them all for every gatherer was slow. A node's `res` never changes.
var _cache_nodes := {}
var _cache_by_res := {} # res -> [nodes]
var _cache_live: Array = [] # nodes that grow, regrow or move (not trees or boulders), refreshed every second
var _cache_live_t := 0.0
var _cache_nodes_key: Array = [] # [the nodes array, its size, _cache_nodes_rev] when the tables were made
## Bumped only where nodes are added or removed (add_node, forget_node), and kept in the
## tables' key: the global next_id was in it before, so every birth, building or beast made
## between two gathers invalidated the tables of every node on the map. Not saved (a _cache):
## a loaded game's tables are made afresh at the first ask, as its list is.
var _cache_nodes_rev := 0
func node_by_id(id: int) -> E.ResNode:
	if id < 0: return null
	_index_nodes()
	return _cache_nodes.get(id)

## The nodes that give `res` (food, wood, stone, herbs...), depleted ones included.
func nodes_of(res: String) -> Array:
	_index_nodes()
	return _cache_by_res.get(res, [])

func _index_nodes() -> void:
	if _cache_nodes_key.size() == 3 and is_same(_cache_nodes_key[0], nodes) and _cache_nodes_key[1] == nodes.size() and _cache_nodes_key[2] == _cache_nodes_rev: return
	_cache_nodes.clear()
	_cache_by_res.clear()
	for n in nodes:
		_cache_nodes[n.id] = n
		if not _cache_by_res.has(n.res): _cache_by_res[n.res] = []
		_cache_by_res[n.res].append(n)
	_cache_nodes_key = [nodes, nodes.size(), _cache_nodes_rev]
	_cache_live_t = 0.0

func pred_by_id(id: int) -> E.Predator:
	for p in predators:
		if p.id == id: return p
	return null

func arch(u: E.Unit) -> String:
	return D.TRAITS.get(u.traits[0], D.TRAITS["cautious"])["arch"]

func unit_level(u: E.Unit) -> int:
	var s := 0
	for k in D.SKILLS: s += u.lv(k)
	return 1 + s / 2

## False for buildings of the rival clans' villages.
func ours(s: E.Structure) -> bool: return not s.owner.begins_with("rival:")

func pop_cap() -> int:
	var c := 0
	for s in our_built():
		c += int(D.STRUCTURES[s.type].get("cap", 0))
	return c

## Our built buildings of `type`, indexed once a tick (people ask this every tick:
## the fires, the fields; never a loop over every structure per person). A _cache.
var _cache_built := {}
var _cache_built_t := -1.0
var _cache_serving := {} # role -> our built buildings serving it (serving(), rebuilt with built_of's)
## A building was lost or changed outside the usual paths: built_of() looks again.
func buildings_changed() -> void:
	structs_changed() # (clears built_of()'s and near_warmth()'s tables at once)
func built_of(type: String) -> Array:
	if _cache_built_t != time or not _lists_hold(): # (outside a tick or a hold a building may have been changed by hand: look again)
		_cache_built_t = time
		_cache_built = {}
		_cache_serving = {}
		for s in structures:
			if not s.built or not ours(s): continue
			if _cache_built.has(s.type): _cache_built[s.type].append(s)
			else: _cache_built[s.type] = [s]
	return _cache_built.get(type, [])

## Our buildings that stand, in the order of `structures` (the rival clans' villages are most
## of that list, and were walked past one building at a time by every rule that scans).
## Made once a tick, and made again at once when a building rises, falls, is demolished or
## is finished (structs_changed(): nothing stale within the tick, as the scans were exact).
## Read-only.
var _cache_ours: Array = []
var _cache_ours_key: Array = [] # [tick, structures, size, _cache_structs_n] when they were listed
var _cache_structs_n := 0 # bumped whenever a building is added, removed, rises or falls
func structs_changed() -> void:
	_cache_structs_n += 1
	_cache_built_t = -1.0 # (built_of() looks again, even within the same tick)
	_cache_warm_t = -2.0 # (and the warmth grid, which is keyed to _cache_built_t)
## A counter bumped whenever a building is added, removed, finished or lost: the renderer
## caches what only changes then (a wall's gates, its posts' keys).
func structures_rev() -> int: return _cache_structs_n
func our_built() -> Array:
	if not (_lists_hold() and _cache_ours_key.size() == 4 and _cache_ours_key[0] == _cache_serial and is_same(_cache_ours_key[1], structures) and _cache_ours_key[2] == structures.size() and _cache_ours_key[3] == _cache_structs_n):
		_cache_ours = []
		for s in structures:
			if not s.built or not ours(s): continue
			_cache_ours.append(s)
		_cache_ours_key = [_cache_serial, structures, structures.size(), _cache_structs_n]
		_cache_sgrid = {}
	return _cache_ours

## Our standing buildings by grid cell (as wide as the usual reach asked for), made from
## our_built(): who is near a place without walking the list. In no particular order. A _cache.
const STRUCT_CELL := 200.0
var _cache_sgrid := {}
func structs_near(p: Vector2, r: float) -> Array:
	our_built()
	if _cache_sgrid.is_empty():
		for s in _cache_ours:
			var k := Vector2i(floori(s.pos.x / STRUCT_CELL), floori(s.pos.y / STRUCT_CELL))
			if _cache_sgrid.has(k): _cache_sgrid[k].append(s)
			else: _cache_sgrid[k] = [s]
	var out: Array = []
	var x0 := floori((p.x - r) / STRUCT_CELL)
	var x1 := floori((p.x + r) / STRUCT_CELL)
	var y0 := floori((p.y - r) / STRUCT_CELL)
	var y1 := floori((p.y + r) / STRUCT_CELL)
	for x in range(x0, x1 + 1):
		for y in range(y0, y1 + 1):
			for s in _cache_sgrid.get(Vector2i(x, y), []):
				if s.pos.distance_to(p) < r: out.append(s)
	return out

## Fuel (rules.json fuel): in winter the fires burn wood, per head and more at night.
func fuel_rate() -> float:
	var f: Dictionary = RULES["fuel"]
	if not hz.winter(): return 0.0
	return float(f["per_head"]) * living().size() * (float(f["night_mult"]) if is_day_part("dark") else 1.0)

## Winter, and no wood left to keep the fires going: bonfires give no warmth.
func out_of_fuel() -> bool: return hz.winter() and stock["wood"] < 1.0

func _burn_fuel(dt: float) -> void:
	var r := fuel_rate()
	if r <= 0.0: return
	stock["wood"] = maxf(0.0, stock["wood"] - r * dt)
	if stock["wood"] < 1.0 and day() != fuel_warn_day:
		fuel_warn_day = day()
		alert(tr(RULES["fuel"]["alert"]), D.VILLAGE, "danger")

## Our built buildings that serve `role` (structures.json "serves": warmth, gather, haven, sleep).
func serving(role: String) -> Array:
	built_of("") # (renews the caches when they are stale)
	if _cache_serving.has(role): return _cache_serving[role]
	var out: Array = []
	for t in D.STRUCTURES:
		if float(D.STRUCTURES[t].get("serves", {}).get(role, 0.0)) > 0.0: out.append_array(built_of(t))
	_cache_serving[role] = out
	return out

## How much of its role's full reach a building has (0: it doesn't serve that role).
func serves(s: E.Structure, role: String) -> float:
	return float(D.STRUCTURES[s.type].get("serves", {}).get(role, 0.0))

## Whether buildings of `type` are outdated now (structures.json obsolete.when holds): the
## planner builds no more of them at the village and puts out those others cover (improve.gd).
func obsolete(type: String) -> bool:
	var o = D.STRUCTURES.get(type, {}).get("obsolete", {})
	return o is Dictionary and not o.is_empty() and story.holds(o.get("when", {}))

## The nearest of our buildings serving `role` to `p` (any side of the water), or null.
func nearest_serving(role: String, p: Vector2) -> E.Structure:
	var best: E.Structure = null
	for s in serving(role):
		if best == null or s.pos.distance_to(p) < best.pos.distance_to(p): best = s
	return best

## How near a fire someone must be to be warm by it.
func warm_reach() -> float: return 110.0 * inv.mul("warmth") # (fire-making: twice as far, config/techs.json)

## What warms, by grid cell: each fire is listed in every cell its warmth reaches, so a person
## asks only their own cell (built with the building index; asked for every person every tick;
## a town of a thousand has ~40 fires). A _cache.
var _cache_warm := {}
var _cache_warm_reach := {} # building id -> how far its warmth reaches (already times warm_reach())
var _cache_warm_t := -2.0
var _cache_warm_cell := 1.0

func near_warmth(u: E.Unit) -> bool:
	if in_hut(u): return true
	if out_of_fuel(): return false # (the fires have burned down: no wood to feed them)
	_warm_index()
	var c := Vector2i(floori(u.pos.x / _cache_warm_cell), floori(u.pos.y / _cache_warm_cell))
	for s in _cache_warm.get(c, []):
		var th: float = float(_cache_warm_reach.get(s.id, 0.0))
		if th > 0.0 and s.pos.distance_squared_to(u.pos) < th * th: return true # (the reach now: it doubles with fire)
	return false

## The warmth phase of the turn (docs/turn_model.md step 1): who among `units` stands
## within a fire's reach, by place, worked out on the turn's threads before anyone moves.
## {"warm": PackedByteArray by place in units, "pos": where each stood, "rev": the
## buildings' counter (structs_changed()) it was made at}. A person who has moved since, or a building changed
## (a fire built or burnt mid-tick), is asked afresh by near_warmth(): the answers are the
## same as asking each in turn.
func _warmth_phase() -> Dictionary:
	var pos := PackedVector2Array()
	pos.resize(units.size())
	var k := 0
	for u in units:
		pos[k] = u.pos
		k += 1
	var ctx := _warm_packed().duplicate() # (its arrays are shared, not copied: packed arrays copy on write)
	ctx["pos"] = pos
	var warm := PackedByteArray()
	for part in _cache_turn.run(Needs.warmth, ctx, pos.size()): warm.append_array(part)
	return {"warm": warm, "pos": pos, "rev": _cache_structs_n}

## The fires' warmth by cell (near_warmth()'s tables), made again when the buildings change,
## and the same as packed arrays for the warmth kernel (turn/needs.gd): "cell", "x0", "y0",
## "w", "h", "start", "items", "fire", "reach".
var _cache_warm_packed := {}
func _warm_index() -> void:
	var r := warm_reach()
	var warm: Array = serving("warmth") # (also renews the building index)
	if _cache_warm_t != _cache_built_t or not _lists_hold(): # (outside a tick or a hold: look afresh, as built_of() does)
		_cache_warm_t = _cache_built_t
		_cache_warm = {}
		_cache_warm_reach = {}
		_cache_warm_cell = r
		var reach := {} # building id -> how far it warms (the per-person loop reads this, not the tables)
		for s in warm:
			reach[s.id] = r * serves(s, "warmth")
			_cache_warm_cell = maxf(_cache_warm_cell, reach[s.id])
		for s in warm: # every cell its warmth can reach (so a person asks only their own cell)
			var th: float = reach[s.id]
			var x0 := floori((s.pos.x - th) / _cache_warm_cell)
			var x1 := floori((s.pos.x + th) / _cache_warm_cell)
			var y0 := floori((s.pos.y - th) / _cache_warm_cell)
			var y1 := floori((s.pos.y + th) / _cache_warm_cell)
			for x in range(x0, x1 + 1):
				for y in range(y0, y1 + 1):
					var k := Vector2i(x, y)
					if _cache_warm.has(k): _cache_warm[k].append(s)
					else: _cache_warm[k] = [s]
		_cache_warm_reach = reach
		_cache_warm_packed = {}

## near_warmth()'s tables as packed arrays (a grid of cells, each listing its fires), for
## the warmth kernel; made when first asked after the tables change.
func _warm_packed() -> Dictionary:
	_warm_index()
	if not _cache_warm_packed.is_empty(): return _cache_warm_packed
	var fire := PackedVector2Array()
	var reach := PackedFloat64Array()
	var at := {} # building id -> its index in fire
	var x0 := 0
	var y0 := 0
	var x1 := -1
	var y1 := -1
	for k in _cache_warm:
		if x1 < x0: # (the first cell)
			x0 = k.x
			x1 = k.x
			y0 = k.y
			y1 = k.y
		x0 = mini(x0, k.x)
		x1 = maxi(x1, k.x)
		y0 = mini(y0, k.y)
		y1 = maxi(y1, k.y)
	var w := x1 - x0 + 1 if x1 >= x0 else 0
	var h := y1 - y0 + 1 if y1 >= y0 else 0
	var start := PackedInt32Array()
	start.resize(w * h + 1)
	var items := PackedInt32Array()
	for cy in h:
		for cx in w:
			start[cy * w + cx] = items.size()
			for s in _cache_warm.get(Vector2i(cx + x0, cy + y0), []):
				if not at.has(s.id):
					at[s.id] = fire.size()
					fire.append(s.pos)
					reach.append(float(_cache_warm_reach.get(s.id, 0.0)))
				items.append(at[s.id])
	start[w * h] = items.size()
	_cache_warm_packed = {"cell": _cache_warm_cell, "x0": x0, "y0": y0, "w": w, "h": h,
		"start": start, "items": items, "fire": fire, "reach": reach}
	return _cache_warm_packed

## A building's radius: a wall piece's half length, else its type's.
func struct_r(s: E.Structure) -> float:
	if s.a != s.b: return s.size * 0.5
	return float(D.STRUCTURES[s.type]["r"])

## What laying out `type` costs (a wall's: by its length `size`, walls.cost_of; 0 = a ring of
## the type's own radius round a point).
func place_cost(type: String, size := 0.0) -> Dictionary:
	var sd: Dictionary = D.STRUCTURES[type]
	if sd.get("wall", false): return walls.cost_of(type, size if size > 0.0 else TAU * float(sd["r"]))
	return {"wood": ceili(sd["wood"]), "stone": ceili(sd.get("stone", 0)), "work": float(sd["work"])}

## Inside our walls: every way out crosses one that stands (people there fight better).
func inside_wall(p: Vector2) -> bool:
	return walls.inside_def(p) > 0.0

## The DEF our walls give the people inside them (config/structures.json "inside_def"; the
## weakest of the walls round p, 0 outside: walls.inside_def).
func wall_def(p: Vector2) -> float:
	return walls.inside_def(p)

## Whether `hazard` (lightning, wildfire, flood, quake) can knock building s down
## (config/structures.json "hazards").
func hit_by(s: E.Structure, hazard: String) -> bool:
	return hazard in D.STRUCTURES[s.type].get("hazards", [])

func struct_near(type: String, p: Vector2, r: float) -> bool:
	for s in structs_near(p, r): # (the grid: a few buildings near, not the whole list)
		if s.type == type: return true
	return false

# ------------------------------------------------------------------ stats
## How much of a blow gets through a defence `def` (rules.json combat.armor): armor / (armor + def).
func armor_mult(def: float) -> float:
	var k := float(RULES["combat"]["armor"])
	return k / (k + def)

## A blow's roll: a random factor in rules.json combat.spread.
func blow_roll() -> float:
	var sp: Array = RULES["combat"]["spread"]
	return randf_range(float(sp[0]), float(sp[1]))

## Raise the tribe's devotion by x, never past rules.json devotion.max.
func add_devotion(x: float) -> void:
	devotion = minf(float(RULES["devotion"]["max"]), devotion + x)

func unit_atk(u: E.Unit) -> float:
	var a := u.atk * (1.0 + 0.15 * u.lv("combat"))
	a += inv.atk_bonus() # (the methods' and inventions' effects: polished tools +2)
	if evo.has_trad("warrior_initiation"): a += 2
	if has_bronze(): a *= 1.6
	elif knows_find("obsidian"): a *= 1.15 # black-glass blades
	if struct_near("weapon_rack", u.pos, 160): a *= 1.2
	a *= arms.atk_mult(u) # (the weapon they carry, and how well they know it)
	a *= careers.atk_mult(u) # (a warrior by trade)
	if u.role == "contract":
		var c = contracts.by_id(u.contract_id)
		if c and c.flags.get("blessed", false): a *= 1.15 # the war dance
	return a

func unit_def(u: E.Unit) -> float:
	var parts := unit_def_parts(u)
	return (float(parts[0]) + float(parts[1])) * float(parts[2])

## A person's defence in its parts (the blow contract, docs/battle.md §3.4): [what they wear and
## are (body: their own, the methods', bronze), where they stand (place: a wall, a rally), the
## Centurion aura's multiplier]. unit_def() is (body + place) x the multiplier.
func unit_def_parts(u: E.Unit) -> Array:
	var body := u.def * (1.0 + 0.15 * u.lv("combat"))
	body += inv.add("def") # (hide tailoring +2, and the rest)
	if has_bronze(): body += 3
	var place := wall_def(u.pos)
	place += crisis.def_bonus(u) # (rallied together)
	var mult := 1.0
	var aura: Dictionary = SKILL_RULES["aura"]
	for o in units_near(u.pos, float(aura["radius"])): # Centurion Aura (the grid: only those near)
		if o != u and ranks.has(o, "combat", aura["rank"]) and o.pos.distance_to(u.pos) < float(aura["radius"]):
			mult = float(aura["def_mult"])
			break
	return [body, place, mult]

## One of ours lands a blow of `dmg` on a beast or clan warrior (the attack job and battle.gd):
## the weapon's practice, the harm (x1.8 on a critical blow), the combat experience.
func blow_on_pred(u: E.Unit, p: E.Predator, dmg: float, crit: bool) -> void:
	arms.used(u)
	damage_pred(p, dmg * 1.8 if crit else dmg, u, crit)
	gain_xp(u, "combat", 1.2)

## A clan warrior lands a blow of `dmg` on another clan's (battle.gd: clans at war with each
## other, battle.wars). The fallen is the clan's loss, not a deed of ours.
func blow_clan_on_clan(a: E.Predator, t: E.Predator, dmg: float) -> void:
	a.struck_t = time
	t.hp -= dmg
	t.hit_t = time
	popup(t.pos + Vector2(randf_range(-8, 8), -20), tr("-%d") % roundi(dmg), Color("#ffd0d0"))
	if battle.went_down(t): return
	if t.hp <= 0 and not t.dead:
		t.dead = true
		battle.on_fall(t, a)
		rivals.on_clan_loss(t)

## A beast or clan warrior lands a blow of `dmg` on one of ours (update_predator and battle.gd).
func blow_on_unit(p: E.Predator, prey: E.Unit, dmg: float) -> void:
	p.struck_t = time
	hurt_unit(prey, dmg, p)
	danger.note("struck", prey.pos, p, prey) # (the tribe remembers where: danger.gd)
	react.trigger("attacked", {"victim": prey, "attacker": p, "at": prey.pos})
	popup(prey.pos + Vector2(0, -20), tr("-%d") % roundi(dmg), Color("#ff8080"))

const BASE_SPEED := 58.0 # (a person's walk, units a second, before their state and the ground)
## How fast u walks on open ground, as a person choosing work reckons a trip: their pace,
## the weather and the tribe's inventions (unit_speed() adds their state and the ground).
func walk_speed(u: E.Unit) -> float:
	return BASE_SPEED * u.spd * hz.speed_mult() * inv.mul("speed")

func unit_speed(u: E.Unit) -> float:
	var s := BASE_SPEED * u.spd
	if u.hp < u.max_hp * 0.3 and inv.add("steady") <= 0.0 and battle.state_of(u) != "routed": s *= 0.7 # (bone setting; running for their life, the wounded keep up: battle.gd)
	if u.job.get("type", "") == "explore": s *= 1.15 # scouts travel light
	if evo.has_trad("wayfinders"): s *= 1.1
	s *= hz.speed_mult() * inv.mul("speed")
	if u.carry_amt > 0: s *= 0.95 if u.ox else 0.85 # loads slow the walk home
	return s * roads.speed_at(u.pos) * life.speed_mult(u) * careers.speed_mult(u) # (trails and roads; weariness, hurry; a scout at their trade)

func work_mul(u: E.Unit) -> float: return (0.9 if u.has_trait("lazy") else 1.0) * (0.6 if u.sick > 0 else 1.0) * hz.work_mult() * folk.work_mult() * inv.mul("work") * policy.crew_work(u) * life.work_mult(u) * careers.work_mult(u) * soc.order_mult()
## The share of the stores above the first 30 food that spoils a second (pottery, salt, the
## season, inventions and buildings lower it).
func spoil_rate() -> float:
	return 0.0025 * soc.spoil_mult() * (0.5 if knows_find("salt") else 1.0) * hz.spoil_mult() * inv.spoil_mult()

## How much faster a person works at a skill's level (config/society.json work.skill_curve:
## one concave curve for every kind of work, docs/society.md §3).
var SOC_WORK: Dictionary = preload("res://scripts/config.gd").load_cfg("society")["work"]
func skill_mult(lv: int) -> float:
	var c: Array = SOC_WORK["skill_curve"]
	return float(c[clampi(lv, 0, c.size() - 1)])
func carry_cap(u: E.Unit) -> int: return (15 if u.ox else 10) + inv.carry_bonus()
## Food storage: the village keeps FOOD_STORE_BASE, and each built building of ours its type's `store` (structures.json: the Granary) more;
## anything over that rots at FOOD_ROT per second (config/rules.json "survival").
var FOOD_STORE_BASE: int = int(RULES["survival"]["store_base"])
var FOOD_ROT: float = float(RULES["survival"]["rot"])
func food_cap() -> int:
	var c := FOOD_STORE_BASE + inv.store_bonus()
	for s in our_built():
		c += int(D.STRUCTURES[s.type].get("store", 0))
	return c
## Hunger per unit of distance walked: a villager walking all day gets ~70% hungrier.
var WALK_HUNGER: float = float(RULES["survival"]["walk_hunger"])

# ------------------------------------------------------------------ XP & memory
## Skill levels and XP (rules.json "skills").
var SKILL_RULES: Dictionary = RULES["skills"]
## The highest skill level (the levels past routine work are ranks: ranks.gd).
var MAX_LV: int = int(SKILL_RULES["max_lv"])

## The XP it takes to go from level `lv` to the next.
func xp_need(lv: int) -> float: return float(SKILL_RULES["xp_base"]) + lv * float(SKILL_RULES["xp_per_lv"])

## Routine XP: levels rise to the top of the person's rank band (ranks.cap) and then wait,
## full, for the next rank's trial. Plain level-ups are quiet: a small popup, no log line.
func gain_xp(u: E.Unit, skill: String, amt: float) -> void:
	var s: Dictionary = u.skills[skill]
	if u.dead: return
	s["t"] = time # (practised: it doesn't fade for a while, fade_skills())
	var top := ranks.cap(u, skill)
	if s["lv"] >= MAX_LV or (s["lv"] >= top and s["xp"] >= xp_need(s["lv"])): return
	var trads: Dictionary = SKILL_RULES["tradition_xp"]
	for t in trads:
		if trads[t].has(skill) and evo.has_trad(t): amt *= float(trads[t][skill])
	s["xp"] += amt
	u.xp_acc += amt
	var reached := false
	while s["lv"] < top and s["xp"] >= xp_need(s["lv"]):
		s["xp"] -= xp_need(s["lv"])
		s["lv"] += 1
		ranks.levelled()
		reached = s["lv"] >= top
		popup(u.pos + Vector2(0, -34), tr("LEVEL UP! %s Lv.%d") % [tr(D.SKILL_NAMES[skill]).split(" ")[0], s["lv"]], Color("#7ff0ff"))
		if u.role == "contract": contracts.on_level(u)
	if s["lv"] >= top and s["lv"] < MAX_LV: s["xp"] = minf(s["xp"], xp_need(s["lv"])) # (it fills, and waits for the trial)
	if reached and s["lv"] < MAX_LV: ranks.on_full(u, skill)

## Unused skills fade (rules.json skills.fade, docs/families.md §4.9): called once a game day
## (`days` = how many have passed), it lowers what each living grown-up hasn't practised for
## `grace` days: their skills, never below the lowest level of the rank they hold (a rank is
## never lost) nor below their peak × retain, and their weapons' mastery (arms.fade()).
## Proficiency only: ranks, methods and deeds stay. Returns how many levels were lost.
var fade_t := 0.0 # (game seconds since the last fading)
func fade_skills(days := 1.0) -> int:
	var fc: Dictionary = SKILL_RULES.get("fade", {})
	if not fc.get("on", false) or not (days > 0.0): return 0
	var lost := 0
	for u in living():
		if u.role == "child": continue
		for k in u.skills:
			var s: Dictionary = u.skills[k]
			var c: Dictionary = fc.duplicate()
			c.merge(fc.get("skills", {}).get(k, {}), true)
			var lo := ranks.min_lv(ranks.rank(u, k))
			lost += fade_one(s, days, c, lo, xp_need)
		lost += arms.fade(u, days)
	return lost

## One skill's (or weapon's) fading over `days` by the numbers `c` (grace, rate, hold, retain):
## `s` is its {lv, xp, t, peak}, `lo` the level it may not go under on its own account,
## `need` the XP a level takes (a Callable of the level). Returns the levels lost.
func fade_one(s: Dictionary, days: float, c: Dictionary, lo: int, need: Callable) -> int:
	var lv := int(s["lv"])
	s["peak"] = maxi(int(s.get("peak", 0)), lv)
	if not s.has("t"): s["t"] = time # (never practised in this game: its grace starts now)
	if lv <= 0 or time - float(s["t"]) < float(c["grace"]) * D.DAY_LEN: return 0
	var bottom := maxi(lo, int(floor(float(s["peak"]) * float(c["retain"]))))
	if lv <= bottom: return 0
	var xp := float(s["xp"]) - days * float(c["rate"]) / (1.0 + float(c["hold"]) * lv)
	var n := 0
	while xp < 0.0 and lv > bottom:
		lv -= 1
		n += 1
		xp += float(need.call(lv))
	s["lv"] = lv
	s["xp"] = maxf(xp, 0.0)
	return n

## Memory stream: the rules.json memory `keep` most impactful events, at most `per_kind` (or
## `kinds`) of one kind, so that a run of the same happening (a raid's deaths) doesn't wash out
## the rest. `kind` groups memories of the same sort ("loss", "kill", "winter"...); "" makes
## the memory a kind of its own. `who`: the people the memory names, as add_log's: the
## sheet turns their names into links that select them.
func remember(u: E.Unit, text: String, impact: int, kind := "", who: Array = []) -> void:
	if u == null or u.memory.any(func(m): return m["text"] == text): return # (the same thing once)
	var M: Dictionary = RULES["memory"]
	var names: Array = []
	for o in who:
		if o != null: names.append({"id": o.id, "name": tr(o.name)})
	u.memory.append({"day": day(), "text": text, "impact": impact, "t": time, "kind": kind if kind != "" else text, "who": names})
	u.memory.sort_custom(func(a, b):
		if a["impact"] != b["impact"]: return a["impact"] > b["impact"]
		return a.get("t", -1e9) > b.get("t", -1e9))
	if kind != "": # (sorted, so of this kind the last ones give way)
		var cap := int(M["kinds"].get(kind, M["per_kind"]))
		var n := 0
		for i in range(u.memory.size()):
			if u.memory[i].get("kind", "") == kind: n += 1
		for i in range(u.memory.size() - 1, -1, -1):
			if n <= cap: break
			if u.memory[i].get("kind", "") == kind:
				u.memory.remove_at(i)
				n -= 1
	if u.memory.size() > int(M["keep"]): u.memory.resize(int(M["keep"]))

# ------------------------------------------------------------------ movement
## The point someone actually walks to for a target: clamped to the map, and off deep
## water to the near shore (a rule may name a place in the river; nobody walks into it).
func walk_target(target: Vector2) -> Vector2:
	var t := Vector2(clampf(target.x, 10, D.W - 10), clampf(target.y, 10, D.H - 10))
	if D.is_water(t): t = D.shore(t, 8.0)
	if nat.flooded(t): t = nat.flood_edge(t) # (nor into the spring flood: to its edge)
	return t

## `by_trails`: a person picks their way over worn ground on each stretch of land
## (roads.way()); false for a straight dash (a fighter after a foe).
func set_dest(e, target: Vector2, by_trails := true) -> void:
	var t := walk_target(target)
	e.path = D.route(e.pos, t, nat.flooding()) # over the fords and bridges where rivers lie between (in flood: by a bridge, if one leads there)
	if e is E.Unit:
		e.dest = t
		bridges.note(e, e.pos, e.path) # (the walk counted: where a bridge would save the most)
		if by_trails and roads.routing_on(): e.path = _by_trails(e.pos, e.path) # (after the walk is counted: bridges weigh the crossings)

## The legs of a route walked over worn ground: each leg on one stretch of land becomes the
## way roads.way() finds; a leg across water (a ford, a bridge) stays straight.
func _by_trails(from: Vector2, legs: Array) -> Array:
	var out: Array = []
	var p := from
	for q in legs:
		if D.same_side(p, q) and D.ford_at(p) < 0 and D.bridge_at(p) < 0: out.append_array(roads.way(p, q))
		else: out.append(q)
		p = q
	return out

func go_to(u: E.Unit, t: Vector2) -> void:
	if u.dest == null or u.path.is_empty() or (u.dest as Vector2).distance_to(walk_target(t)) > 14:
		set_dest(u, t)

## Moves an entity along its path. Returns true once the path is finished. Walls block
## everyone (walls.gd): the way to each waypoint goes round them and through the gates
## open to the mover (walls.leg), and no step crosses one that stands.
func step_move(e, dt: float, spd: float) -> bool:
	if not _cache_parts_on: return _step_move_raw(e, dt, spd)
	var t0 := Time.get_ticks_usec()
	var r = _step_move_raw(e, dt, spd)
	part("  of all: step_move (movement)", Time.get_ticks_usec() - t0)
	return r

func _step_move_raw(e, dt: float, spd: float) -> bool:
	if e.path.is_empty(): return true
	var wp: Vector2 = e.path[0]
	var by_wall := not (e is E.Guardian) and walls.active() # (Yinglong flies)
	if by_wall:
		var to = walls.leg(e, wp, dt)
		if to == null: return false # (shut out: at the wall, hacking at it or waiting)
		if to != wp: # (on the way round a wall: toward the next point of it)
			var dd: float = e.pos.distance_to(to)
			var st := spd * (0.55 if D.wading(e.pos) else 1.0) * dt
			var q: Vector2 = to if dd <= st else e.pos + (to - e.pos) / dd * st
			if walls.crossing(e.pos, q, e) != null:
				walls.stuck(e)
				return false
			if e is E.Unit:
				e.walked += minf(dd, st) * (1.5 if e.carry_amt > 0 else 1.0)
				soc.note_walk_time(e, dt * minf(dd, st) / maxf(st, 1e-6))
			e.pos = q
			return false
	var wet: bool = e is E.Unit and nat.flooded(e.pos) # (caught by the spring flood)
	var sp := spd * (0.55 if D.wading(e.pos) or wet else 1.0) # (wading is slow; a bridge's deck is not)
	var d: float = e.pos.distance_to(wp)
	var step := sp * dt
	if wet: # (the water rose round them: out of it first, then on their way)
		var out: Vector2 = nat.flood_edge(e.pos, 2.0)
		var od: float = e.pos.distance_to(out)
		var q: Vector2 = out if od <= step else e.pos + (out - e.pos) / od * step
		if not D.is_water(q) and not (by_wall and walls.crossing(e.pos, q, e) != null):
			e.walked += minf(od, step)
			soc.note_walk_time(e, dt * minf(od, step) / maxf(step, 1e-6))
			e.pos = q
			return false
	if d <= step:
		if e is E.Unit and weigh.hold_at_flood(e, wp): return false
		if e is E.Unit and not wet and nat.flooded(wp): # (a waypoint the flood rose over: passed by, not waded to)
			e.path.pop_front()
			return e.path.is_empty()
		if by_wall and walls.crossing(e.pos, wp, e) != null:
			walls.stuck(e)
			return false
		if e is E.Unit:
			e.walked += d * (1.5 if e.carry_amt > 0 else 1.0)
			soc.note_walk_time(e, dt * d / maxf(step, 1e-6))
		e.pos = wp
		e.path.pop_front()
		return e.path.is_empty()
	var np: Vector2 = e.pos + (wp - e.pos) / d * step
	if e is E.Unit and weigh.hold_at_flood(e, np): return false # (the river is in flood: wait on the bank)
	if D.is_water(np) and not D.is_water(e.pos): # slide along the bank
		var sh := D.shore(np, 1.0)
		var info := D.river_info(e.pos)
		np = sh if info["d"] >= D.RIVER_HALF else e.pos
	if e is E.Unit and not wet and nat.flooded(np): np = nat.flood_edge(np, 1.0) # (and along the spring flood's edge: hold_at_flood above kept those bound across it waiting)
	if by_wall and walls.crossing(e.pos, np, e) != null:
		walls.stuck(e)
		return false
	if e is E.Unit:
		e.walked += step * (1.5 if e.carry_amt > 0 else 1.0) # a load is heavier going
		soc.note_walk_time(e, dt)
	e.pos = np
	if e is E.Unit and wear_w > 0:
		var wi := clampi(int(np.x / WEAR_CELL), 0, wear_w - 1) + clampi(int(np.y / WEAR_CELL), 0, wear_h - 1) * wear_w
		wear[wi] = minf(1.0, wear[wi] + dt * 0.18)
		if _cache_worn_at.size() == wear.size() and _cache_worn_at[wi] == 0:
			_cache_worn_at[wi] = 1
			_cache_worn.append(wi)
	return false

func approach(u: E.Unit, t: Vector2, near: float, dt: float) -> bool:
	if u.pos.distance_to(t) <= near:
		u.path.clear()
		return true
	var goal := walk_target(t) # (a target in the river is reached from its near bank)
	if u.pos.distance_to(goal) <= near:
		u.path.clear()
		return true
	go_to(u, goal)
	step_move(u, dt, unit_speed(u))
	return u.pos.distance_to(t) <= near or u.pos.distance_to(goal) <= near

# ------------------------------------------------------------------ jobs
## Call after editing `u`'s job in place (a key of u.job, not a new job): who is at what
## counts them again (society.gd hands_now(); replacing u.job or u.role does it itself).
func jobs_changed(u: E.Unit) -> void:
	E.Unit.touched(u)

func set_job(u: E.Unit, job: Dictionary, key := "") -> void:
	if u.role == "leaving" and job.get("type") != "depart": return
	slot_drop(u) # (the place their old job holds at a node, given up)
	u.job = job
	u.job_key = key
	u.job_t = time
	u.path.clear()
	u.dest = null
	u.gather_t = 0.0
	u.face = null
	slot_take(u) # (and the place the new one holds, if it goes to a node)

## Make u's current job a stint (rules.json vice.steward `shift`): when it is over they
## come back idle (a gatherer hauls the load home first) and are given what is needed then.
## Orders from the chieftain have no shift; the Steward's and a trade's work do.
func give_shift(u: E.Unit) -> void:
	if u.job.is_empty(): return
	var sh: Array = RULES["vice"]["steward"]["shift"]
	u.job["shift_end"] = time + randf_range(float(sh[0]), float(sh[1]))

## Walk to a configured civic workplace and mark the person inside only after they arrive.
## If the workplace was lost while they were working, the job falls back to its old outdoor spot.
func enter_indoor(u: E.Unit, j: Dictionary, dt: float, near: float) -> bool:
	var id: int = int(j.get("indoor_id", -1))
	if id >= 0:
		var s := struct_by_id(id)
		if s != null and s.built and ours(s):
			j["at"] = s.pos
			if u.inside != s.id:
				if not approach(u, s.pos, near, dt): return false
				u.pos = s.pos
				u.inside = s.id
			return true
		j.erase("indoor_id")
		u.inside = -1
	return approach(u, j.get("at", u.pos), near, dt)

func assign_move(u: E.Unit, p: Vector2) -> void: set_job(u, {"type": "move", "to": p})
func assign_flee(u: E.Unit) -> void:
	set_job(u, {"type": "move", "to": u.home + Vector2(randf_range(-30, 30), randf_range(-30, 30)), "flee": true})
func assign_gather(u: E.Unit, res: String, opts := {}) -> void:
	set_job(u, {"type": "gather", "res": res, "node_id": opts.get("node_id", -1),
		"dropoff": opts.get("dropoff", -1), "area": opts.get("area", null), "area_r": opts.get("area_r", 2000.0),
		"bank": opts.get("bank", -1), "phase": "collect"}, opts.get("key", ""))
func assign_build(u: E.Unit, s: E.Structure, key := "") -> void: set_job(u, {"type": "build", "struct_id": s.id}, key)
## Roam around `center` (within r) looking for finds of `group` (a search quest).
func assign_seek(u: E.Unit, center: Vector2, r: float, group: String, key := "") -> void:
	set_job(u, {"type": "seek", "seek": group, "center": center, "r": r, "to": center}, key)

func assign_attack(u: E.Unit, p: E.Predator, key := "") -> void: set_job(u, {"type": "attack", "target_id": p.id}, key)
func assign_ritual(u: E.Unit, p: Vector2, key := "") -> void:
	var s: E.Structure = soc.indoor_site(u, "ritual")
	var j := {"type": "ritual", "at": s.pos if s != null else p, "elapsed": 0.0}
	if s != null: j["indoor_id"] = s.id
	set_job(u, j, key)
func assign_experiment(u: E.Unit, p: Vector2, label: String, key := "") -> void:
	var s: E.Structure = soc.indoor_site(u, "experiment")
	var j := {"type": "experiment", "at": s.pos if s != null else p, "label": label}
	if s != null: j["indoor_id"] = s.id
	set_job(u, j, key)
## AoE2-DE-style auto-scout: keep walking to the nearest unexplored land.
func assign_explore(u: E.Unit) -> void: set_job(u, {"type": "explore", "to": null})

## Node id -> how many people are working it: counted once a tick (a _cache), and kept up
## as find_node() hands nodes out within the tick.
var _cache_claims := {}
var _cache_claims_t := -1.0
func node_claims() -> Dictionary:
	if _cache_claims_t != time:
		_cache_claims_t = time
		_cache_claims = {}
		for u in units:
			if not u.dead and u.job.has("node_id"): _cache_claims[u.job["node_id"]] = _cache_claims.get(u.job["node_id"], 0) + 1
	return _cache_claims

## `kinds`: only nodes of these kinds (a career's trade); [] = any. `who`: the one who would
## go: the trip is weighed for them (weigh.gd: places they can't come back from in the cold
## are left out, beasts count against a place); null = by distance alone.
func find_node(res: String, from: Vector2, bank: int, max_dist: float, kinds: Array = [], who: E.Unit = null) -> E.ResNode:
	if not _cache_parts_on: return _find_node_raw(res, from, bank, max_dist, kinds, who)
	var t0 := Time.get_ticks_usec()
	var r = _find_node_raw(res, from, bank, max_dist, kinds, who)
	part("  of all: find_node (decide)", Time.get_ticks_usec() - t0)
	return r

func _find_node_raw(res: String, from: Vector2, bank: int, max_dist: float, kinds: Array = [], who: E.Unit = null) -> E.ResNode:
	var wctx: Dictionary = weigh.plan(who, res) if who != null else {}
	var best: E.ResNode = null
	var best_score := INF
	var claims_of := node_claims() # node id -> people already working it
	var prefer := {} # kind -> the ways' preference (looked up once per kind)
	var quarry := can("tools") # (stone-working: once, not per node)
	for n in nodes_of(res):
		if n.amount < 1 or (not kinds.is_empty() and not n.kind in kinds): continue
		var d2: float = n.pos.distance_squared_to(from) # (cheap checks first: thousands of trees in a forest)
		if d2 > max_dist * max_dist: continue
		var d := sqrt(d2)
		if n.kind == "boulder" and not quarry: continue
		if D.FINDS.has(n.kind) and not _can_gather_find(n): continue
		if bank >= 0 and D.region_at(n.pos) != bank: continue
		if nat.flooded(n.pos): continue # (under the spring flood)
		var claims: int = claims_of.get(n.id, 0)
		if not prefer.has(n.kind): prefer[n.kind] = inv.add("prefer", n.kind)
		var score := d * 1.4 + claims * 70.0 + (60.0 if n.kind == "deer" else 0.0) + (0.0 if is_explored(n.pos) else 900.0) - float(prefer[n.kind])
		if not wctx.is_empty():
			if score >= best_score or not weigh.fits(wctx, n.pos): continue # (cheap checks first)
			score += weigh.penalty(wctx, n.pos)
		if score < best_score:
			best_score = score
			best = n
	return best

# ------------------------------------------------------------------ unit update
## Whether the cold can kill now (winter, or a weather deadly with cold), asked once a tick:
## every person's needs, the freezing reaction and the warm response ask it, and it only
## changes with the season or the weather, which change in hz.update — after the people
## loop — so the value is the same for the whole tick.
var _cache_cold_kill := false
var _cache_cold_kill_t := -1.0
func cold_kill() -> bool:
	if in_tick() and _cache_cold_kill_t == time: return _cache_cold_kill
	_cache_cold_kill = hz.cold_can_kill()
	if in_tick(): _cache_cold_kill_t = time
	return _cache_cold_kill

## `warm_at`: 1 or 0 if the turn's warmth phase already said whether `u` stands within a
## fire's reach (by place alone: indoors and fuel are asked here), -1 to ask now.
func update_unit(u: E.Unit, dt: float, warm_at := -1) -> void:
	u.doing = ""
	var indoors: bool = u.job.get("type", "") == "craft" or u.job.has("inside") or u.job.has("indoor_id") # (a craft, or an idle chore done in the house)
	if u.inside >= 0 and not indoors: u.inside = -1 # (indoors only while at that work)
	if u.dead: return
	if _cache_parts_on:
		var nt := Time.get_ticks_usec()
		unit_needs(u, dt, warm_at)
		part("  of people: needs (unit_needs)", Time.get_ticks_usec() - nt)
	else: unit_needs(u, dt, warm_at)
	u.cd -= dt
	u.xp_flush_t -= dt
	if u.xp_acc >= 1 and u.xp_flush_t <= 0:
		popup(u.pos + Vector2(0, -22), tr("+%d EXP") % roundi(u.xp_acc))
		u.xp_acc = 0
		u.xp_flush_t = 1.6

	# Freezing: the "freezing" reactions (go to the nearest fire).
	if cold_kill() and u.job.get("type", "") != "warm" and not in_hut(u): react.trigger("freezing", {"victim": u, "at": u.pos})
	if u.role == "envoy" and u.job.get("type", "") != "envoy" and u.resume_job.get("type", "") != "envoy":
		u.role = "" # recalled: the mission is off
		# In a battle the battle moves them while they step back, run, rally or leave the field (battle.gd)
	if hunt.pinned(u): # (a saber-tooth sprang on them with nobody near and holds them down: they can neither run nor strike)
		u.path = []
		u.act = str(hunt.C["stalk"].get("pin_act", ""))
		u.doing = ""
		return
	if battle.drive_unit(u, dt): return
		# Self-defense or flight when attacked
	if time - u.last_hit_t < float(RULES["defense"]["hit_secs"]) and u.attacker_id >= 0:
		var p := pred_by_id(u.attacker_id)
		if p and not p.dead and not p.fleeing:
			var low := u.hp < u.max_hp * float(RULES["defense"]["flee_below"])
			var jt: String = u.job.get("type", "")
			if u.role == "child":
				if not u.job.get("flee", false): assign_flee(u)
			elif jt == "explore":
				assign_flee(u)
				popup(u.pos + Vector2(0, -26), tr("Scout retreats!"), Color("#ff9b7a"))
			elif low and not battle.has(u) and not u.has_trait("belligerent") and not u.job.get("flee", false): # (in a battle, the battle's nerve decides)
				assign_flee(u)
				popup(u.pos + Vector2(0, -26), tr("Flees!"), Color("#ff9b7a"))
			elif not low and jt != "attack" and jt != "move" and not hunt.avoid(u, p): # (alone and no match for it: runs to the others)
				set_aside(u)
				assign_attack(u, p, u.job_key)

	if _night_rest(u, dt): return
	if life.waking(u): return
	var jt0: String = u.job.get("type", "")
	if folk.festival_on() and u.role in ["", "child"] and u.home.distance_to(D.VILLAGE) < 60 and jt0 != "attack" and not u.job.get("flee", false) and not u.job.get("react", false) and jt0 != "bury":
		folk.dance(u, dt)
		return
	if u.role == "child" and u.job.is_empty():
		folk.play(u, dt)
		return
	if u.job.is_empty():
		unit_idle(u, dt)
		return
	soc.note_work_time(u, dt)
	var j := u.job
	if j.has("shift_end") and time >= float(j["shift_end"]) and u.resume_job.is_empty(): # (the stint is done: back to the pool, to be given what is needed now)
		if j["type"] == "gather" and u.carry_amt > 0: j["last_load"] = true # (home with the load first)
		else:
			set_job(u, {})
			return
	match j["type"]:
		"move":
			u.act = "Fleeing" if j.get("flee", false) else "Moving"
			if approach(u, j["to"], 4, dt):
				if j.get("hold", false): u.act = str(j.get("act", "Standing ready")) # (a crisis order or a muster: stay until it is over)
				elif u.resume_job.get("type", "") == "explore":
					u.resume_job = {}
					assign_explore(u)
					u.job_t = u.resume_t
				elif j.get("react", false): # (out of danger: back to work)
					end_errand(u)
				else:
					set_job(u, {})
		"gather":
			_do_gather(u, j, dt)
		"bury":
			_do_bury(u, j, dt)
		"tend":
			_do_tend(u, j, dt)
		"field":
			_do_field(u, j, dt)
		"cover":
			react.do_cover(u, j, dt)
		"aid":
			react.do_aid(u, j, dt)
		"warm":
			react.do_warm(u, j, dt)
		"shelter":
			react.do_shelter(u, j, dt)
		"firefight":
			react.do_firefight(u, j, dt)
		"look":
			react.do_look(u, j, dt)
		"startle":
			react.do_startle(u, j, dt)
		"life":
			life.do_act(u, j, dt)
		"meal":
			life.do_meal(u, j, dt)
		"depart":
			life.do_depart(u, j, dt)
		"art":
			folk.do_art(u, j, dt)
		"craft":
			soc.do_craft(u, j, dt)
		"heal":
			soc.do_heal(u, j, dt)
		"keep_order":
			soc.do_keep_order(u, j, dt)
		"train":
			soc.do_train(u, j, dt)
		"cook":
			soc.do_cook(u, j, dt)
		"trade_trip":
			folk.do_trade(u, j, dt)
		"build":
			var s := struct_by_id(j["struct_id"])
			if s == null or (s.built and not s.reno):
				set_job(u, {})
				return
			var sd: Dictionary = D.STRUCTURES[s.type]
			var wall: bool = s.a != s.b
			var tgt: Vector2 = s.pos
			var near: float = sd["r"] + 10.0
			if wall: # (a wall piece: work beside it, on their own side of it)
				var on: Vector2 = Geometry2D.get_closest_point_to_segment(u.pos, s.a, s.b)
				var side: Vector2 = (u.pos - on).normalized() if u.pos.distance_to(on) > 1.0 else (s.b - s.a).normalized().orthogonal()
				tgt = on + side * (float(walls.C["thick"]) + 4.0)
				near = 8.0
			if s.type == "roadworks": # (a road: work along it, stretch by stretch)
				tgt = roads.next_cell_pos(s) + Vector2(cos(u.id), sin(u.id)) * 8.0
				near = 14.0
			if not s.paid:
				u.act = "Waiting for materials"
				return
			if approach(u, tgt, near, dt):
				var speed := dt * (1.0 + 0.12 * u.lv("craft")) * work_mul(u) * (1.2 if evo.has_trad("makers_pride") else 1.0) * inv.mul("build")
				gain_xp(u, "craft", dt * 0.9)
				evo.practice(u, "build", dt)
				evo.drift("spiritual", -0.005 * dt)
				u.doing = "build"
				if s.reno:
					u.act = ("Upgrading " if s.upgrade != "" else "Renovating ") + sd["name"]
					s.reno_progress += speed
					if s.reno_progress >= reno_need(s): finish_reno(s, u)
				else:
					u.act = "Building " + sd["name"]
					s.progress += speed
					if s.type == "roadworks": roads.progress(s)
					if s.progress >= s.work: complete_structure(s, u)
			else:
				u.act = "Walking to " + sd["name"]
		"seek":
			u.act = {"food": "Searching for new foods", "medicine": "Searching for healing plants", "ore": "Searching for stones and ores"}.get(j["seek"], "Searching for new foods")
			if approach(u, j["to"], 8, dt): # there: on to another likely spot
				var c: Vector2 = j["center"]
				for k in 8:
					var q: Vector2 = c + Vector2.from_angle(randf() * TAU) * sqrt(randf()) * float(j["r"])
					q = Vector2(clampf(q.x, 30, D.W - 30), clampf(q.y, 40, D.H - 40))
					if not D.in_river(q) and D.region_at(q) == D.region_at(c):
						j["to"] = q
						break
		"attack":
			var p := pred_by_id(j["target_id"])
			var tracking: bool = time < float(j.get("hunt_until", -1.0)) # (a hunting party after a man-eater follows it as it flees: danger.gd)
			if p == null or p.dead or p.fled or (p.fleeing and not tracking) or not battle.may_strike(u, p): # (the routed past the pursuit's reach: let go)
				if not u.resume_job.is_empty():
					var rj := u.resume_job
					u.resume_job = {}
					set_job(u, rj, u.resume_key)
					u.job_t = u.resume_t # back to the old job: not a new (night) order
				else:
					set_job(u, {})
				return
			u.act = "Fighting"
			if hunt.holding(u, p, dt): return # mustering with the band, or fallen back hurt
			u.doing = "fight"
			if not arms.ranged(u).is_empty(): # (a sling or a bow: from afar)
				hunt.shoot(u, p, dt)
				return
			var reach := arms.reach(u)
			if not battle.room(u, p): # (no room at it: another foe with room, or wait a step off for a place, battle.gd)
				var alt = battle.free_foe(u)
				if alt is E.Predator:
					j["target_id"] = alt.id
					jobs_changed(u)
					p = alt
				else:
					approach(u, p.pos, reach + 14.0, dt)
					u.face = p.pos
					return
			var at := hunt.spot(u, p) # (a place in the ring round it)
			approach(u, at, reach - 2.0 if at == p.pos else 4.0, dt)
			var close := u.pos.distance_to(p.pos) <= reach
			u.face = p.pos if close else null
			if close and u.cd <= 0:
				u.cd = arms.cd(u)
				var dmg := unit_atk(u) * blow_roll() * armor_mult(p.def) * hunt.dmg_mult(u, p) * battle.blow_mult(u, p)
				battle.on_blow(u, p, dmg)
				var crit := randf() < 0.05 * u.lv("forage") + arms.crit(u)
				blow_on_pred(u, p, dmg, crit)
		"envoy":
			if j.get("parley", false):
				u.act = "Parleying"
				return
			if approach(u, rivals.parley_spot(j["clan"]), 10, dt):
				j["parley"] = true
				u.act = "Parleying"
				rivals.envoy_arrived(u, j["clan"])
			else:
				u.act = "Travelling as envoy"
		"experiment":
			if enter_indoor(u, j, dt, 8):
				u.act = "Experimenting: " + j["label"]
				u.doing = "experiment"
				gain_xp(u, "lore", dt * 0.3)
				gain_xp(u, "craft", dt * 0.2)
			else:
				u.act = "Walking to the workshop"
		"explore":
			u.act = "Scouting"
			var threat := active_predators_near(u.pos, react.reach_of("beast_seen"))
			if not threat.is_empty(): # scouts and beasts: the "beast_seen" reactions
				threat.sort_custom(func(a, b): return a.pos.distance_to(u.pos) < b.pos.distance_to(u.pos))
				j["to"] = null # (a fresh scouting target afterwards)
				react.trigger("beast_seen", {"victim": u, "danger": threat[0].pos, "attacker": threat[0]})
				if u.job.get("type", "") != "explore": return
			var tgt: Variant = j.get("to")
			if tgt != null and time >= float(j.get("weigh_t", 0.0)): # (weighed again now and then, like gathering)
				j["weigh_t"] = time + float(weigh.C["recheck"])
				if not weigh.fits(weigh.plan(u, "", "explore"), tgt): tgt = null
			if tgt == null: # (a scout walks all the way to the spot they set out for, looking as they go: seen from afar is not searched)
				tgt = explore_target(u)
				if tgt == null:
					set_job(u, {})
					var unsafe = explore_target(u, false) # (there is land to see, but not within a safe walk)
					if unsafe != null:
						var why := weigh.why_not(weigh.plan(u, "", "explore"), unsafe)
						weigh.note_refused(u, why if why != "" else "cold")
						popup(u.pos + Vector2(0, -30), tr("Too cold to scout further") if why in ["", "cold"] else tr(weigh.refusal(why)["popup"]), Color("#a8d8ff"))
					else: popup(u.pos + Vector2(0, -30), tr("Nothing left to explore"), Color("#9fd0ff"))
					return
				j["to"] = tgt
			if approach(u, tgt, 12, dt): j["to"] = null
			gain_xp(u, "forage", dt * 0.12)
			evo.practice(u, "explore", dt)
			evo.drift("settled", -0.01 * dt)
		"ritual":
			if enter_indoor(u, j, dt, 6):
				u.act = "Performing ritual"
				u.doing = "ritual"
				var boost := ritual_mult(u.pos)
				if evo.has_trad("ancestor_rites"): boost *= 1.3
				stock["lore"] += dt * 0.22 * (1.0 + 0.2 * u.lv("lore")) * boost
				add_devotion(dt * 0.07 * (1.0 + 0.1 * u.lv("lore")) * (1.3 if evo.has_trad("ancestor_rites") else 1.0) * inv.mul("devotion"))
				evo.practice(u, "ritual", dt)
				evo.drift("spiritual", 0.01 * dt)
				gain_xp(u, "lore", dt * 0.6)
				j["elapsed"] = j.get("elapsed", 0.0) + dt
			else:
				u.act = "Walking to ritual ground"

func _dropoff_point(j: Dictionary, u: E.Unit) -> Vector2:
	if j["dropoff"] >= 0:
		var c = contracts.by_id(j["dropoff"])
		if c: return c.site
	var best: Vector2 = D.VILLAGE # the nearest of our settlements takes the load (food: a Granary too)
	for p in settlements():
		if p.distance_to(u.pos) < best.distance_to(u.pos): best = p
	if j["res"] == "food":
		for s in built_of("granary"):
			if s.pos.distance_to(u.pos) < best.distance_to(u.pos): best = s.pos
	return best

## Where u stands to work node `n`, their `slot` being their place among those working it: a
## place of their own round the node (a dropoff gets one by u.id too), so that a crowd at one
## shoal or tree does not stand on one spot. A shoal lies in the water and is fished from the
## bank: those places string out along it, side to side, `spread` (rules.json gathering) apart.
func gather_spot(u: E.Unit, n: E.ResNode, near: float, slot: int) -> Vector2:
	if D.is_water(n.pos):
		var t: Vector2 = D.river_info(n.pos)["t"]
		if t.is_zero_approx(): t = Vector2.RIGHT
		var k := floorf((slot + 1) / 2.0) * float(RULES["gathering"]["spread"]) # (0, +1, -1, +2, -2 places along the bank)
		return walk_target(n.pos + t * k * (1.0 if slot % 2 == 0 else -1.0))
	return walk_target(n.pos + Vector2.from_angle(float(slot) * 2.39996) * near * 0.8) # (the golden angle, as the sleepers round the fire)

## The first place at node `id` that nobody holds (a job says which place it is): a gatherer
## taking a node nobody works gets place 0, the next one place 1, and so on.
## The places held are kept in `_cache_slot_use` (node id -> place -> how many hold it),
## given up and taken as jobs change (`slot_drop` before an edit of a job's node or place,
## `slot_take` after, and `set_job` for both), so asking scans the few places round a node
## and not every person: a town re-weighs its gatherers often, and the scan was O(people)
## per node taken. A job given a node without a place holds place 0 until it works, as the
## scan always counted it. `_cache_slot_check` (a test) compares every answer against the
## scan it replaces, and heals the tables when a test edits a job in place.
var _cache_slot_use := {}
var _cache_slot_built := false
var _cache_slot_check := false
var _cache_slot_hits := 0
var _cache_slot_wrong := 0
func _free_slot(id: int) -> int:
	if not _cache_slot_built: _slots_build()
	var kept := _slot_lowest(id)
	if not _cache_slot_check: return kept
	var scan := {}
	for u in units:
		if u.dead or int(u.job.get("node_id", -1)) != id: continue
		scan[int(u.job.get("slot", 0))] = true
	var k := 0
	while scan.has(k): k += 1
	_cache_slot_hits += 1
	if k != kept:
		_cache_slot_wrong += 1
		_slots_build() # (healed: the game goes on with exact tables)
		return k
	return kept
func _slot_lowest(id: int) -> int:
	var m: Dictionary = _cache_slot_use.get(id, {})
	var k := 0
	while int(m.get(k, 0)) > 0: k += 1
	return k
func _slots_build() -> void:
	_cache_slot_use = {}
	_cache_slot_built = true
	for u in units:
		if u.dead: continue
		var nid := int(u.job.get("node_id", -1))
		if nid < 0: continue
		var k := int(u.job.get("slot", 0))
		var m: Dictionary = _cache_slot_use.get(nid, {})
		m[k] = int(m.get(k, 0)) + 1
		_cache_slot_use[nid] = m
## Give up the place `u`'s job holds at a node: call before editing the job's `node_id` or
## `slot`, or before clearing its job (a death, a departure). Before the tables are first
## asked there is nothing to give up (then nothing was ever counted).
func slot_drop(u: E.Unit) -> void:
	if not _cache_slot_built: return
	var j: Dictionary = u.job
	var nid := int(j.get("node_id", -1))
	if nid < 0: return
	var k := int(j.get("slot", 0))
	var m: Dictionary = _cache_slot_use.get(nid, {})
	var c := int(m.get(k, 0))
	if c <= 1: m.erase(k)
	else: m[k] = c - 1
	if m.is_empty(): _cache_slot_use.erase(nid)
## Take the place `u`'s job now holds at a node: call after setting its `node_id` and
## `slot`. The first take makes the tables, counting everyone's job as it stands.
func slot_take(u: E.Unit) -> void:
	if not _cache_slot_built:
		_slots_build()
		return
	var j: Dictionary = u.job
	var nid := int(j.get("node_id", -1))
	if nid < 0: return
	var k := int(j.get("slot", 0))
	var m: Dictionary = _cache_slot_use.get(nid, {})
	m[k] = int(m.get(k, 0)) + 1
	_cache_slot_use[nid] = m

func _do_gather(u: E.Unit, j: Dictionary, dt: float) -> void:
	var cap := carry_cap(u)
	if j["phase"] == "deliver" or u.carry_amt >= cap:
		j["phase"] = "deliver"
		var dp := _dropoff_point(j, u) + Vector2((u.id * 13) % 30 - 15, (u.id * 7) % 30 - 15)
		u.act = "Hauling " + j["res"]
		if approach(u, dp, 20, dt):
			if u.carry_amt > 0: deposit(u, j, u.carry_amt)
			u.carry_amt = 0
			if j.get("last_load", false):
				set_job(u, {})
				return
			j["phase"] = "collect"
			var kept := node_by_id(j["node_id"]) if j["node_id"] >= 0 else null # back to a half-butchered kill (rules.json gathering)
			if kept == null or not kept.kind in RULES["gathering"]["return_to"]:
				slot_drop(u) # (the place they had at the old node)
				j["node_id"] = -1
				jobs_changed(u) # (food_kind() reads it)
		return
	var n := node_by_id(j["node_id"]) if j["node_id"] >= 0 else null
	if n != null and nat.flooded(n.pos): n = null # (the flood rose over it: another, out of the water)
	if n != null and time >= float(j.get("weigh_t", 0.0)): # (weighed again now and then: the cold, their health)
		j["weigh_t"] = time + float(weigh.C["recheck"])
		if not weigh.fits(weigh.plan(u, j["res"]), n.pos): n = null
	if n == null or n.amount < 1:
		var from: Vector2 = j["area"] if j["area"] != null else u.pos
		n = find_node(j["res"], from, j["bank"], j["area_r"], [], u)
		if n == null:
			if u.carry_amt > 0:
				j["phase"] = "deliver"
				return
			var some := find_node(j["res"], from, j["bank"], j["area_r"]) # (there is some, but not within a safe walk: why not?)
			var why := weigh.why_not(weigh.plan(u, j["res"]), some.pos) if some else ""
			u.act = str(weigh.refusal(why)["act"]) if why != "" else "No %s nearby" % j["res"]
			if why != "" and u.role == "" and u.job_key == "": # (an ordinary person gives it up; a crew waits for its leader)
				weigh.note_refused(u, why)
				set_job(u, {})
			return
		var k := _free_slot(n.id) # (their place among those working it: where they stand; asked before the job changes, as the scan always was)
		slot_drop(u) # (the place they had, if any: a node gone or worked out)
		j["slot"] = k
		j["node_id"] = n.id
		slot_take(u)
		jobs_changed(u) # (food_kind() reads it)
		var cl := node_claims()
		cl[n.id] = int(cl.get(n.id, 0)) + 1 # (the next to look this tick sees it taken)
		j["weigh_t"] = time + float(weigh.C["recheck"])
	if not j.has("slot"):
		var k := _free_slot(n.id) # (sent to a node, not picked by them: where they stand; place 0 as counted until now)
		slot_drop(u)
		j["slot"] = k
		slot_take(u)
	if n.kind == "boulder" and not can("tools"):
		set_job(u, {})
		popup(u.pos + Vector2(0, -30), tr("Needs Polished Stone Tools"), Color("#ff9b7a"))
		return
	var fd: Dictionary = D.FINDS.get(n.kind, {})
	if not fd.is_empty() and not _can_gather_find(n):
		if u.pos.distance_to(n.pos) < 90 and not knows_find(n.kind) and not can_recognise(u, n.kind):
			set_job(u, {})
			popup(u.pos + Vector2(0, -30), tr("%s doesn't know what to make of it") % tr(u.name), Color("#ff9b7a"))
			return
		if knows_find(n.kind): # known but not workable now (tools, frozen river)
			set_job(u, {})
			popup(u.pos + Vector2(0, -30), tr("Needs Polished Stone Tools") if fd.get("needs", "") == "tools" else tr("The river is frozen"), Color("#ff9b7a"))
			return
	var near: float = D.node_kind(n.kind, "near")
	if approach(u, gather_spot(u, n, near, int(j.get("slot", 0))), 6.0, dt):
		if n.kind == "deer": # the hunt
			evo.practice(u, "hunt", 3.0)
			n.kind = "carcass"
			n.dead_t = time
			n.from_deer = true
			n.vel = Vector2.ZERO
			gain_xp(u, "forage", 3)
			gain_xp(u, "combat", 1)
			arms.hunted(u)
			if randf() < 0.05 * u.lv("forage"):
				popup(u.pos + Vector2(0, -30), tr("Lethal strike!"), Color("#ffb36b"))
				n.amount += 5
		u.act = fd["act"] if not fd.is_empty() else D.node_kind(n.kind, "act")
		u.doing = D.node_kind(n.kind, "doing")
		u.face = n.pos # (they work with their eyes on what they are taking)
		var base: float = fd["rate"] if not fd.is_empty() else D.node_kind(n.kind, "rate")
		var rate := base * float(soc.work_val("gather").get(j["res"], 1.0)) * skill_mult(u.lv("forage")) * soc.tool_mult_for(u, j["res"]) * work_mul(u)
		if evo.has_trad("peaceful_ways"): rate *= 1.2
		var activity: String = fd["practice"] if not fd.is_empty() else D.node_kind(n.kind, "practice")
		rate *= inv.gather_mult(n.kind, activity)
		evo.practice(u, activity, dt * fd.get("practice_x", 1.0))
		match activity:
			"hunt", "berry": evo.drift("settled", -0.006 * dt)
			_: evo.drift("spiritual", -0.004 * dt)
		u.gather_t += dt * rate
		while u.gather_t >= 1 and n.amount >= 1:
			u.gather_t -= 1
			n.amount -= 1
			u.carry_type = j["res"]
			u.carry_kind = n.kind
			u.carry_amt += 1
			if n.kind == "honey" and not can("fire") and randf() < 0.06: # no smoke: the bees fight back
				hurt_unit(u, 2.0, null)
				popup(u.pos + Vector2(0, -30), tr("Stung!"), Color("#ffd36b"))
			if u.carry_amt >= cap:
				j["phase"] = "deliver"
				break
		if n.amount < 1: _deplete(n)
	elif n.kind == "boulder":
		u.act = "Walking to the rocks"
	else:
		u.act = "Walking to forest" if n.kind == "tree" else "Walking to food"

func _deplete(n: E.ResNode) -> void:
	if n.kind == "tree":
		n.kind = "stump"
		n.regrow_t = 140
	elif n.kind == "carcass" or n.kind == "boulder" or (D.FINDS.has(n.kind) and D.FINDS[n.kind]["regrow"] <= 0.0):
		_node_gone(n) # (a worked-out seam is gone; plants grow back)

## A node leaves the map without its story (a herd's winter migration, hazards.gd): the
## tables of nodes are kept exact as for any node gone, without a reindex per node.
func forget_node(n: E.ResNode) -> void:
	nodes.erase(n)
	_cache_nodes_rev += 1
	# keep the id/resource tables exact without re-scanning every node: a big hunt rots many
	# carcasses, and a full _index_nodes() per one was O(nodes) each time
	if _cache_nodes_key.size() == 3 and is_same(_cache_nodes_key[0], nodes) and _cache_nodes_key[1] == nodes.size() + 1 \
			and _cache_nodes_key[2] == _cache_nodes_rev - 1 and _cache_nodes.get(n.id) == n:
		_cache_nodes.erase(n.id)
		var same: Array = _cache_by_res.get(n.res, [])
		same.erase(n)
		_cache_nodes_key[1] = nodes.size()
		_cache_nodes_key[2] = _cache_nodes_rev
		_cache_live_t = 0.0 # (the live list drops it next update, as a full reindex did)

## A node is used up (a butchered or rotted carcass, a worked-out seam): it leaves the map,
## and a deer taken brings the herds back in time (no new herds arrive in winter).
func _node_gone(n: E.ResNode) -> void:
	forget_node(n)
	if n.from_deer and not hz.winter(): # how many come depends on the hunt
		var hm := inv.mul("herd")
		for i in floori(hm) + (1 if randf() < hm - floorf(hm) else 0): spawn_deer(n.bank, true)

## A carcass keeps carcass_fresh seconds, then its meat rots at carcass_rot a second (cold
## slows it: carcass_winter); rotted away, it is gone (rules.json gathering).
func _rot(n: E.ResNode, dt: float, winter: bool) -> void:
	if n.amount < 1.0: return # (already gone: the list of live nodes is refreshed once a second)
	if n.dead_t < 0.0: n.dead_t = time # (an old save's kill: fresh from now)
	var g: Dictionary = RULES["gathering"]
	if time - n.dead_t < float(g["carcass_fresh"]): return
	n.amount -= float(g["carcass_rot"]) * dt * (float(g["carcass_winter"]) if winter else 1.0)
	if n.amount < 1.0: _node_gone(n)

## The food ledger: every food that came into the stores, by where it came from ("gather:<node
## kind>", "field:<structure type>", "idle:<structure type>" (a building's own yield), "pens",
## "trade", "tribute", "plunder", "contracts"), and every food that went out ("eaten",
## "spoiled", "rotted", "oxen", "births", "raided", "paid", "flood"), summed over the game.
## Read by tools/metrics.gd (its society report) and a game master (food_summary()).
var food_ledger := {"in": {}, "out": {}}
var _cache_idle_src := {} # "idle:<type>" sources, made once (the stores' yield asks them per building a tick)
func note_food(way: String, src: String, amt: float) -> void:
	if amt <= 0.0 or not way in ["in", "out"]: return
	food_ledger[way][src] = float(food_ledger[way].get(src, 0.0)) + amt

## The food ledger as a plain dictionary (a game master's view of where the food comes from
## and goes): {in: {source: amount}, out: {use: amount}}, summed over the game.
func food_summary() -> Dictionary: return food_ledger.duplicate(true)

func deposit(u: E.Unit, j: Dictionary, amt: int) -> void:
	var kind := u.carry_kind # (_find_effects clears it)
	gain_xp(u, "forage", amt * 0.45)
	_find_effects(u, amt)
	if j["dropoff"] >= 0:
		var c = contracts.by_id(j["dropoff"])
		if c and contracts.is_running(c):
			contracts.deposit(c, j["res"], amt, u)
			return
	stock[j["res"]] += amt
	if j["res"] == "food": note_food("in", "gather:" + (kind if kind != "" else "?"), amt)
	if kind == "carcass":
		var hides := amt * float(RULES["gathering"].get("hides_per_meat", 0.0))
		give({"hides": hides}) # (a butchered kill gives its hide)
		soc.note_yield("hides", hides) # (measured as it comes in: what a tannery can count on)
	soc.note_yield(j["res"], amt)
	popup(u.pos + Vector2(0, -12), tr("+%d %s") % [amt, tr(j["res"])], {"wood": Color("#d8b483"), "stone": Color("#c8c8d0")}.get(j["res"], Color("#f0a07a")))

func complete_structure(s: E.Structure, u: E.Unit) -> void:
	structs_changed() # (the buildings change: built_of() and near_warmth() look again)
	if s.type == "roadworks": # a finished road is part of the ground, not a building
		s.progress = s.work
		roads.progress(s)
		structures.erase(s)
		add_log(tr("The road is finished."), "build", [u] if u else [])
		return
	s.built = true
	s.progress = s.work
	s.style = evo.era
	var drift: Dictionary = D.STRUCTURES[s.type].get("drift", {})
	var share := 1.0
	if s.a != s.b: # (a wall piece: its share of a wall, and the wall is done when its last piece is)
		walls.on_built(s)
		share = s.size / float(walls.C["cost_len"])
		for v in drift: evo.drift(v, float(drift[v]) * share)
		if structures.any(func(o): return o.a != o.b and o.type == s.type and not o.built and o.owner == s.owner and not o.breached): return
		add_log(tr("%s completed%s.") % [tr(D.STRUCTURES[s.type]["name"]), (tr(" by %s's crew") % tr(u.name)) if u else ""], "build", [u] if u else [])
		if ours(s): react.trigger("built", {"at": s.pos})
		return
	for v in drift: evo.drift(v, float(drift[v]))
	var ob: Dictionary = D.STRUCTURES[s.type].get("on_built", {}) if ours(s) else {} # (structures.json on_built: named verbs)
	if ob.get("tame_ox", false):
		oxen += 1
		ox_care = maxf(ox_care, 80.0)
		last_herd_day = day() # the next calf comes at a later dawn
	if ob.has("log"): add_log(tr(ob["log"]), "build")
	var name: String = tr(D.STRUCTURES[s.type]["name"])
	popup(s.pos + Vector2(0, -30), tr("%s complete!") % name, Color("#b6f28a"), true)
	add_log(tr("%s completed%s.") % [name, (tr(" by %s's crew") % tr(u.name)) if u else ""], "build", [u] if u else [])
	if ours(s): react.trigger("built", {"at": s.pos})
	if u and ours(s) and s.type in ranks.C.get("first_builds", []) and structures.filter(func(o): return o.built and o.type == s.type and ours(o)).size() == 1:
		ranks.deed(u, "raise_first") # (raised the tribe's first of its kind)
	if D.STRUCTURES[s.type].get("on_built", {}).get("guardian", false): summon_guardian(s)

# ------------------------------------------------------------------ natural finds
## Scatter clusters of each find over the map (see D.FINDS "where").
func _place_finds() -> void:
	var trees: Array = nodes.filter(func(n): return n.kind == "tree")
	for id in D.FINDS:
		var fd: Dictionary = D.FINDS[id]
		var made := 0
		var tries := 0
		var want := maxi(1, roundi(fd["count"] * 2 * D.area_k())) # twice the clusters of the old 3600x2400 map, scaled by area
		while made < want and tries < want * 300:
			tries += 1
			var c = _find_spot(fd["where"], trees, made == 0 and fd["group"] != "ore")
			if c == null: continue
			var k_max: int = fd.get("cluster", 2 if fd["group"] == "ore" else 3)
			for k in k_max:
				var p: Vector2 = c + Vector2(randf_range(-30, 30), randf_range(-22, 22)) if k > 0 else c
				if fd["where"] != "river" and D.river_dist(p) < D.RIVER_HALF + 12: continue
				if fd["where"] == "river": # a shoal strings along the shallows
					var info := D.river_info(c)
					p = info["c"] + info["t"] * randf_range(-40, 40) * k
					p = D.river_info(p)["c"] + info["n"] * (D.RIVER_HALF - 26.0)
				p = Vector2(clampf(p.x, 30, D.W - 30), clampf(p.y, 30, D.H - 30))
				var n := add_node(id, fd["res"], p, fd["amount"])
				n.regrow = fd["regrow"]
				n.bank = D.region_at(p)
			made += 1

## A spot for a cluster, or null. near_home: the first cluster of a food or medicine stays
## within reach of the village, so the early game has something to find.
func _find_spot(where: String, trees: Array, near_home: bool) -> Variant:
	var lim := 950.0 if near_home else INF
	var p := Vector2.ZERO
	match where:
		"forest", "forest_edge":
			if trees.is_empty(): return null
			var tr_n = trees.pick_random()
			p = tr_n.pos + (Vector2.from_angle(randf() * TAU) * (randf_range(15, 40) if where == "forest" else randf_range(70, 110)))
		"river", "riverbank":
			if D.RIVERS.is_empty(): return null
			var pts: PackedVector2Array = D.RIVERS[randi() % D.RIVERS.size()]
			var k := randi_range(1, pts.size() - 2)
			var c: Vector2 = pts[k]
			if c.x < 120 or c.y < 120 or c.x > D.W - 120 or c.y > D.H - 120: return null
			if D.FORDS.any(func(f): return f["p"].distance_to(c) < 225.0): return null
			var tg := (pts[k + 1] - pts[k - 1]).normalized()
			var side := -1.0 if randf() < 0.5 else 1.0
			p = c + Vector2(-tg.y, tg.x) * side * ((D.RIVER_HALF - 26.0) if where == "river" else D.RIVER_HALF + randf_range(45, 95))
		"meadow":
			p = Vector2(randf_range(120, D.W - 120), randf_range(120, D.H - 120))
			if trees.any(func(t): return t.pos.distance_to(p) < 80): return null
		"hills_home": # on the tribe's own side of the water
			p = Vector2(randf_range(120, D.W - 120), randf_range(120, D.H - 120))
			if p.distance_to(D.VILLAGE) < 650 or not D.home_side(p) or D.river_dist(p) < 450: return null
		"hills_far": # across the water (or far off, where no river divides the land)
			p = Vector2(randf_range(120, D.W - 120), randf_range(120, D.H - 120))
			if D.river_dist(p) < 400 or (D.home_side(p) and (D.REGIONS.size() > 1 or p.distance_to(D.VILLAGE) < 1800)): return null
	if p.distance_to(D.VILLAGE) < 260 or p.distance_to(D.VILLAGE) > lim: return null
	if where != "river" and D.river_dist(p) < D.RIVER_HALF + 30: return null
	if where == "river" and p.distance_to(D.VILLAGE) < 260: return null
	for def in D.RIVALS:
		if p.distance_to(def["pos"]) < 260: return null
	for lm in D.LANDMARKS:
		if p.distance_to(lm["pos"]) < 100: return null
	return p

## Who can tell what a find is: healing plants need someone with lore; ores, someone who
## knows stone-working (Polished Stone Tools) or has a crafter's eye.
func can_recognise(u: E.Unit, id: String) -> bool:
	match D.FINDS[id].get("needs", ""):
		"lore": return u.lv("lore") >= 1
		"tools": return can("tools") or u.lv("craft") >= 1
	return true

func _can_gather_find(n: E.ResNode) -> bool:
	if not knows_find(n.kind): return false
	if D.FINDS[n.kind].get("needs", "") == "tools" and not can("tools"): return false
	if n.kind == "fish" and hz.winter(): return false # iced over
	return true

## Twice a second: anyone near an unknown find who can recognise it discovers it. Once a day:
## the smelter eats copper and tin.
func _finds_tick(dt: float) -> void:
	find_t -= dt
	if find_t > 0: return
	find_t = 0.5
	var rng_: float = float(DISC.get("range", 80))
	var seek_rng: float = float(DISC.get("seek_range", 140))
	var cell := maxf(rng_, seek_rng)
	var grid := {} # (the people who could notice, by cell of the widest reach, in units order: each find asks only its own and the cells round it, never everyone)
	for u in units:
		if u.dead or u.sleeping or u.role == "child": continue
		var k := Vector2i(floori(u.pos.x / cell), floori(u.pos.y / cell))
		if grid.has(k): grid[k].append(u)
		else: grid[k] = [u]
	var order := {} # (a person's place in units: the near are asked in that order, as when everyone was)
	for i in units.size(): order[units[i]] = i
	for n in nodes if not grid.is_empty() else []:
		if not D.FINDS.has(n.kind) or knows_find(n.kind) or not is_explored(n.pos): continue
		var cx := floori(n.pos.x / cell)
		var cy := floori(n.pos.y / cell)
		var near: Array = []
		for x in range(cx - 1, cx + 2):
			for y in range(cy - 1, cy + 2): near.append_array(grid.get(Vector2i(x, y), []))
		if near.is_empty(): continue
		near.sort_custom(func(a, b): return order[a] < order[b])
		for u in near: # (noticed by chance: skill, temperament and what they are doing count)
			if u.dead or u.sleeping or u.role == "child": continue # (as they are now: a find just made may have changed it)
			var seeking: bool = u.job.get("seek", "") != "" or u.job.get("type", "") == "explore" # (a scout is out looking)
			var lim := seek_rng if seeking else rng_
			if u.pos.distance_squared_to(n.pos) > lim * lim or not can_recognise(u, n.kind): continue
			if randf() < 1.0 - exp(-find_chance(u, n.kind) * 0.5):
				discover_find(n.kind, u, n.pos)
				break
	if can("bronze") and struct_exists("smelter") and day() != smelter_day and not rest_time():
		smelter_day = day()
		if stock["copper"] >= 1 and stock["tin"] >= 1:
			stock["copper"] -= 1
			stock["tin"] -= 1
		else:
			alert(tr("The smelter is cold: it needs copper and tin. Without them, no bronze arms the tribe."), D.VILLAGE, "warn")

var DISC: Dictionary = preload("res://scripts/config.gd").load_cfg("discovery") # how things are discovered (odds)

## The chance per second that `u` notices find `id` when near it (config/discovery.json):
## the find's group, their skill in it, their temperament, what they are doing, its rarity.
func find_chance(u: E.Unit, id: String) -> float:
	var g: Dictionary = DISC.get("groups", {}).get(str(D.FINDS[id].get("group", "food")), {})
	var p := float(g.get("chance", 0.005)) * find_eye(u, str(D.FINDS[id].get("group", "food")))
	var act: Dictionary = DISC.get("activity", {})
	var seek: String = str(u.job.get("seek", ""))
	var jt: String = u.job.get("type", "")
	var k := "default"
	if seek != "": k = "seek" if seek == str(D.FINDS[id].get("group", "")) or seek == "any" else "explore" # (looking for something else: still keen-eyed)
	elif jt in ["explore", "gather", "build"]: k = jt
	p *= float(act.get(k, act.get("default", 1.0)))
	return p * float(DISC.get("finds", {}).get(id, 1.0)) * (float(DISC["remembered"]["chance_mult"]) if rumoured.has(id) else 1.0)

## How keen `u`'s eye is for finds of `group` (1 = no skill, no telling trait): their level in
## the group's skill and their temperament (config/discovery.json groups), as in find_chance().
func find_eye(u: E.Unit, group: String) -> float:
	var g: Dictionary = DISC.get("groups", {}).get(group, {})
	var p := 1.0 + float(g.get("per_lv", 0.3)) * u.lv(str(g.get("skill", "forage")))
	for t in g.get("traits", {}):
		if u.has_trait(t): p *= float(g["traits"][t])
	return p

## The finds of `group` still unknown that `u` could not tell if they walked past them (their needs).
func blind_to(u: E.Unit, group: String) -> Array:
	return D.FINDS.keys().filter(func(id): return D.FINDS[id].get("group", "") == group and not knows_find(id) and not can_recognise(u, id))

func discover_find(id: String, u: E.Unit, at: Vector2) -> void:
	if knows_find(id): return
	known_finds[id] = day()
	rumoured.erase(id)
	if u and u.role == "contract": # a search quest's crew keeps a tally of what it found
		var sc = contracts.by_id(u.contract_id)
		if sc and sc.kind == "seek": sc.flags["found"] = sc.flags.get("found", []) + [id]
	var fd: Dictionary = D.FINDS[id]
	add_log(tr("Discovery! %s found %s: %s") % [tr(u.name), tr(fd["name"]), tr(fd["desc"])], "story", [u])
	popup(at + Vector2(0, -40), tr("Discovered: %s") % tr(fd["name"]), Color("#ffd36b"), true)
	remember(u, tr("found %s on Day %d") % [tr(fd["name"]), day()], 6)
	inv.feat("find", tr("Found %s") % tr(fd["name"]), u, {"desc": tr(fd["desc"]), "source": fd.get("source", ""), "history": fd.get("history", ""), "at": at})
	gain_xp(u, "lore" if fd["group"] == "medicine" else "forage", 5)
	for t in fd.get("seed", {}): evo.seed(t, float(fd["seed"][t]), u) # the insight it brings
	for ax in fd.get("culture", {}): evo.drift(ax, float(fd["culture"][ax]))
	give(fd.get("gives", {}))

## What a load does when it reaches the stores, beyond the food or lore it is.
func _find_effects(u: E.Unit, amt: int) -> void:
	var kind := u.carry_kind
	u.carry_kind = ""
	var fd: Dictionary = D.FINDS.get(kind, {})
	if fd.has("risk"): # (the first loads may harm the gatherer, until the tribe learns which are safe)
		var rk: Dictionary = fd["risk"]
		find_loads[kind] = int(find_loads.get(kind, 0)) + 1
		var n: int = find_loads[kind]
		if n <= int(rk["loads"]) and u.lv("lore") < int(rk["lore_below"]) and randf() < float(rk["chance"]):
			hurt_unit(u, float(rk["hurt"]), null)
			popup(u.pos + Vector2(0, -30), tr(rk["say"]), Color(rk["color"]))
			remember(u, tr(rk["memory"]) % day(), 4)
		elif n == int(rk["loads"]) + 1:
			add_log(tr(rk["learned"]), "story")
	if fd.has("stored"): # (what a load does in the stores)
		var st: Dictionary = fd["stored"]
		if st.has("devotion_per"): add_devotion(amt * float(st["devotion_per"]))
		if st.has("say"): popup(u.pos + Vector2(0, -40), tr(st["say"]), Color(st.get("color", "#ffffff")))
		for ax in st.get("culture", {}): evo.drift(ax, float(st["culture"][ax]))

# ------------------------------------------------------------------ settlements
## Where our people live: the home village, plus every outpost a settle contract founded.
## Our settlements: the village and the sites of settled contracts (the village first). Made
## once a tick: asked for every person, every tick (settlement_of()). Don't change the list.
var _cache_settle: Array = []
var _cache_settle_key: Array = []
## A contract was completed: a new settlement stands, and the list is made again.
func sites_changed() -> void: _cache_settle_key = []
func settlements() -> Array:
	if _lists_hold() and _cache_settle_key.size() == 3 and _cache_settle_key[0] == _cache_serial and _cache_settle_key[1] == contracts.list.size() and is_same(_cache_settle_key[2], contracts.list):
		return _cache_settle
	var out: Array = [D.VILLAGE]
	for c in contracts.list:
		if c.kind == "settle" and c.status == "done" and not merged.has(_place_key(c.site)): out.append(c.site)
	if _lists_hold():
		_cache_settle = out
		_cache_settle_key = [_cache_serial, contracts.list.size(), contracts.list]
	return out

## The settlement a person at `p` sets out from: the nearest of ours on the same land
## (between the same rivers), or Vector2.INF when none is (they are away in the wild).
## Unlike settlement_of(), it never answers across the water: use it for where someone can go.
func home_of(p: Vector2) -> Vector2:
	var best := Vector2.INF
	for q in settlements():
		if D.same_side(p, q) and (best == Vector2.INF or q.distance_to(p) < best.distance_to(p)): best = q
	return best

## Whether `p` is on land where one of our settlements stands (where Task Contracts can set out from;
## the same-side rule of home_of(), not settlement_of()'s plain nearest).
func at_settlement(p: Vector2) -> bool:
	return home_of(p) != Vector2.INF

func beds_at(p: Vector2) -> int:
	var n := 0
	for s in our_built():
		if s.type in SHELTERS and settlement_of(s.pos).distance_to(p) < 1.0: n += int(D.STRUCTURES[s.type]["cap"]) # (the settlement's own beds, however far it has spread)
	return n

## Whether a fire of ours burns at the settlement at `p` (within rules.json beds.fire_reach,
## on its side of the water): a family only moves where it can keep warm and eat.
func warm_at(p: Vector2) -> bool:
	var f := nearest_serving("warmth", p)
	return f != null and D.same_side(f.pos, p) and f.pos.distance_to(p) < float(RULES["beds"]["fire_reach"])

## How full the settlement at `p` is: its people over its beds (people and no beds: INF).
func fullness(p: Vector2) -> float:
	var b := beds_at(p)
	var n := residents_of(p).size()
	return float(n) / float(b) if b > 0 else (INF if n > 0 else 0.0)

func residents_of(p: Vector2) -> Array:
	return units.filter(func(u): return not u.dead and u.home.distance_to(p) < 60)

func settlement_name(p: Vector2) -> String:
	var pl: Dictionary = places.get(_place_key(p), {})
	if str(pl.get("name", "")) != "": return tr(pl["name"])
	for c in contracts.list:
		if c.kind == "settle" and c.site == p: return contracts.settlement_label(c)
	return tr("the village")

# ------------------------------------------------------------------ settlement tiers
func _place_key(p: Vector2) -> String: return "%d,%d" % [roundi(p.x), roundi(p.y)]

## What is known of settlement `at`: {"name", "tier", "day"} ({} before its first look).
func place_of(at: Vector2) -> Dictionary: return places.get(_place_key(at), {})

## Our people whose home is settlement `at` (one of settlements()): the living in the order of
## `units`. Sorted by home once a tick (asked for a person at a time by the tiers), and again
## at once when someone's home changes (homes_changed()), someone dies or is born, or a
## settlement stands. The lists are read-only.
var _cache_people := {} # settlement -> [people]
var _cache_people_key: Array = [] # [tick, the living list's key, settlements(), _cache_moved_n]
var _cache_moved_n := 0 # bumped whenever someone's home changes
func homes_changed() -> void: _cache_moved_n += 1
func people_of(at: Vector2) -> Array:
	var st: Array = settlements()
	var lv: Array = living()
	if not (_lists_hold() and _cache_people_key.size() == 4 and _cache_people_key[0] == _cache_serial and _cache_people_key[1] == _cache_living_key and is_same(_cache_people_key[2], st) and _cache_people_key[3] == _cache_moved_n):
		_cache_people = {}
		for u in lv:
			var h: Vector2 = settlement_of(u.home)
			if _cache_people.has(h): _cache_people[h].append(u)
			else: _cache_people[h] = [u]
		_cache_people_key = [_cache_serial, _cache_living_key, st, _cache_moved_n]
	return _cache_people.get(at, [])

## Built buildings of ours belonging to settlement `at`, in the order of `structures`: sorted
## by home once a tick, and again at once when a building rises, falls, changes hands or a
## settlement stands. Read-only.
var _cache_built_at := {} # settlement -> [buildings]
var _cache_built_at_key: Array = [] # [tick, our_built()'s key, settlements()]
func buildings_of(at: Vector2) -> Array:
	var st: Array = settlements()
	our_built()
	if not (_lists_hold() and _cache_built_at_key.size() == 3 and _cache_built_at_key[0] == _cache_serial and _cache_built_at_key[1] == _cache_ours_key and is_same(_cache_built_at_key[2], st)):
		_cache_built_at = {}
		for b in _cache_ours:
			var h: Vector2 = settlement_of(b.pos)
			if _cache_built_at.has(h): _cache_built_at[h].append(b)
			else: _cache_built_at[h] = [b]
		_cache_built_at_key = [_cache_serial, _cache_ours_key, st]
	return _cache_built_at.get(at, [])

## The one ladder of levels (config/society.json levels, in order; vision_plan 0.4): the
## society model's level and the settlements' tiers are the same rows.
func levels() -> Array:
	var out: Array = []
	var lv: Dictionary = soc.S["levels"]
	for id in lv:
		if lv[id] is Dictionary: out.append(id)
	return out

## What settlement `at` still lacks for level row `t` (society.json levels, its `reach`), in
## words; [] = it meets it. The buildings it asks for are the methods in use.
func tier_lacks(at: Vector2, t: Dictionary) -> Array:
	var out: Array = []
	var r: Dictionary = t.get("reach", {})
	var ppl := people_of(at).size()
	if ppl < int(r.get("pop", 0)): out.append(tr("%d people (has %d)") % [int(r["pop"]), ppl])
	var bs := buildings_of(at)
	var beds := 0
	for s in bs: beds += int(D.STRUCTURES[s.type].get("cap", 0))
	if beds < int(r.get("beds", 0)): out.append(tr("%d beds (has %d)") % [int(r["beds"]), beds])
	for need in r.get("built", []):
		var any: Array = need if need is Array else [need]
		if not bs.any(func(s): return s.type in any): out.append(" / ".join(any.map(func(k): return tr(D.STRUCTURES[k]["name"]) if D.STRUCTURES.has(k) else str(k))))
	if food_cap() < int(r.get("store", 0)): out.append(tr("food stores for %d") % int(r["store"]))
	return out

## The level settlement `at` has reached: the last of the ladder that it and every level
## below meet (society.json levels) — the game master's query, and the society model's level
## for the village (society.level()).
func tier_of(at: Vector2) -> String:
	var l := levels()
	var best: String = l[0]
	for id in l.slice(1):
		if not tier_lacks(at, tier_row(id)).is_empty(): break
		best = id
	return best

## The society.json levels row of level `id` ({} if none).
func tier_row(id: String) -> Dictionary:
	var lv = soc.S["levels"].get(id)
	return lv if lv is Dictionary else {}

## The place of level `id` on the ladder (0 for an unknown id, as an old save's).
func tier_index(id: String) -> int:
	return maxi(levels().find(id), 0)

## Every few seconds: a settlement that has grown into a new tier is named and celebrated.
## (A tier is never lost: the name and the feat were earned.)
func _tiers(dt: float) -> void:
	tier_t -= dt
	if tier_t > 0: return
	var tc: Dictionary = RULES["tiers"]
	tier_t = float(tc["every"])
	for at in settlements():
		var key := _place_key(at)
		if not places.has(key): places[key] = {"name": "", "tier": levels()[0], "day": day()}
		var pl: Dictionary = places[key]
		var now := tier_of(at)
		if tier_index(now) <= tier_index(str(pl["tier"])): continue
		pl["tier"] = now
		pl["day"] = day()
		var tname: String = tr(tier_row(now)["name"])
		if str(pl["name"]) == "":
			var used: Array = places.values().map(func(x): return x["name"])
			var free: Array = tc["names"].filter(func(n): return not n in used)
			pl["name"] = free[0] if not free.is_empty() else "%s %d" % [tc["names"][0], places.size()]
			add_log(tr(tc["named"]) % tr(pl["name"]), "story")
		add_log(tr(tc["log"]) % [tr(pl["name"]), tname], "story")
		inv.feat("settlement", tr(tc["feat"]) % [tr(pl["name"]), tname], null, {"at": at})

## How far the settlement at `at` has spread: its furthest building of ours from its centre,
## with that building's radius (0 for a site with nothing built yet).
func spread_of(at: Vector2) -> float:
	var r := 0.0
	for b in buildings_of(at): r = maxf(r, b.pos.distance_to(at) + struct_r(b))
	return r

## Every rules.json merge `every` s: two of our settlements on the same land that have grown
## together become one (merge.within, or their spreads meet with merge.gap between). Returns
## the site taken in, or Vector2.INF when none was.
func merge_settlements(dt: float) -> Vector2:
	var M: Dictionary = RULES["merge"]
	merge_t -= dt
	if merge_t > 0: return Vector2.INF
	merge_t = float(M["every"])
	var homes := settlements()
	for i in homes.size():
		for j in range(i + 1, homes.size()):
			var a: Vector2 = homes[i]
			var b: Vector2 = homes[j]
			if not D.same_side(a, b): continue
			var d := a.distance_to(b)
			if d >= float(M["within"]) and d >= spread_of(a) + spread_of(b) + float(M["gap"]): continue
			return merge_into(b, a) if _merge_keeps(a, b) else merge_into(a, b)
	return Vector2.INF

## Of two settlements, whether the one at a stays when they merge (the village always; else
## more people, then more buildings, then the older: first in settlements()).
func _merge_keeps(a: Vector2, b: Vector2) -> bool:
	if a == D.VILLAGE or b == D.VILLAGE: return a == D.VILLAGE
	var pa := people_of(a).size()
	var pb := people_of(b).size()
	if pa != pb: return pa > pb
	var ba := buildings_of(a).size()
	var bb := buildings_of(b).size()
	if ba != bb: return ba > bb
	return settlements().find(a) < settlements().find(b)

## The outpost at `from` becomes part of the settlement at `to` (both from settlements(); the
## home village is never taken in): its families make `to` their home, and its buildings count
## toward it. For a game master. Returns `from`, or Vector2.INF if it can't be merged.
func merge_into(from: Vector2, to: Vector2) -> Vector2:
	var homes := settlements()
	if from == to or from == D.VILLAGE or not from in homes or not to in homes: return Vector2.INF
	var was := settlement_name(from)
	var into := settlement_name(to)
	for u in units:
		if not u.dead and settlement_of(u.home) == from: u.home = to
	var key := _place_key(from)
	var pl: Dictionary = places.get(key, {})
	var tpl: Dictionary = places.get(_place_key(to), {})
	if not tpl.is_empty() and str(tpl.get("name", "")) == "" and str(pl.get("name", "")) != "": tpl["name"] = pl["name"] # (the name the people gave it lives on)
	places.erase(key)
	merged[key] = to
	sites_changed()
	homes_changed()
	add_log(tr(RULES["merge"]["log"]) % [was, into], "story")
	return from

## Our settlements for a game master and the personas: name, tier (its level's name) and
## level, people, beds, the constraint that binds at its level (society.md §7) and what the
## next level still needs.
func places_summary() -> Array:
	var l := levels()
	var out: Array = []
	var homes := settlements()
	for i in homes.size():
		var at: Vector2 = homes[i]
		var tier := tier_of(at)
		var row := tier_row(tier)
		var nxt: String = l[mini(tier_index(tier) + 1, l.size() - 1)]
		var beds := 0
		for s in buildings_of(at): beds += int(D.STRUCTURES[s.type].get("cap", 0))
		out.append({"index": i, "name": settlement_name(at), "tier": tr(row["name"]), "level": tier, "binds": tr(row.get("binds", "")), "people": people_of(at).size(), "beds": beds, "at": [roundi(at.x), roundi(at.y)],
			"next": tr(tier_row(nxt)["name"]) if nxt != tier else "", "lacks": tier_lacks(at, tier_row(nxt)) if nxt != tier else []})
	return out

## The building site the Steward would send `u` to, or null: first one of their own
## settlement (a new building, a damaged one to rebuild, whoever founded it, once no
## running contract still works on it, or an old home being renovated), else, for the
## village's people, any new site of the village's.
func site_for(u: E.Unit):
	var home := settlement_of(u.home)
	var far = null
	var best = null
	var best_p := -INF
	for s in structures:
		if not s.paid or not ours(s) or (s.built and not s.reno): continue
		if settlement_of(s.pos) == home and (s.reno or not contracts.works_on(s)):
			var p := soc.site_price(s) # (the site worth most now first, as the planner raised it: not the oldest, so a road never keeps a hut waiting)
			if p > best_p:
				best_p = p
				best = s
			continue
		if far == null and not s.built and s.owner == "village" and home == D.VILLAGE: far = s
	return best if best != null else far

## A crowded settlement (past beds.crowd_at) sends someone to one with room (one at a time, by day).
func _resettle(dt: float) -> void:
	resettle_t -= dt
	if resettle_t > 0: return
	resettle_t = float(RULES["beds"]["resettle_every"])
	if rest_time(): return
	var homes := settlements()
	if homes.size() < 2: return
	var at := float(RULES["beds"]["crowd_at"]) # (crowded past this share of its beds: the same threshold births and sickness read)
	var crowded: Array = homes.filter(func(p): return residents_of(p).size() > beds_at(p) * at)
	if crowded.is_empty(): return
	crowded.sort_custom(func(a, b): return fullness(a) > fullness(b)) # (the most crowded sends first)
	for p in homes:
		if p in crowded or residents_of(p).size() >= beds_at(p) or not warm_at(p): continue # (a free bed and a fire, in a place not crowded: nobody moves back)
		for from in crowded:
			if move_out(from, p) != null: return

## A family moves to settlement `i` (its index in settlements() and places_summary(); 0 is the
## village) from the most crowded other settlement, if it has a free bed. Returns who moved, or null.
func move_to(i: int) -> E.Unit:
	var homes := settlements()
	if i < 0 or i >= homes.size(): return null
	var to: Vector2 = homes[i]
	if residents_of(to).size() >= beds_at(to): return null
	var others: Array = homes.filter(func(p): return p != to)
	others.sort_custom(func(a, b): return fullness(a) > fullness(b))
	for from in others:
		var u := move_out(from, to)
		if u: return u
	return null

## A family of the settlement at `from` (an idle hand or a gatherer, no office holder) moves
## to the settlement at `to` (both from settlements()) and makes it home. For a game master:
## move_to(), the story action `move_out`. Returns who moved, or null.
func move_out(from: Vector2, to: Vector2) -> E.Unit:
	if from == to: return null
	var movers: Array = residents_of(from).filter(func(u): return u.title == "" and spare_hand(u) >= 0)
	if movers.is_empty(): return null
	movers.sort_custom(func(a, b): return spare_hand(a) < spare_hand(b))
	var u: E.Unit = movers[0]
	u.home = to
	homes_changed()
	set_job(u, {"type": "move", "to": to + Vector2(randf_range(-40, 40), randf_range(-30, 30))})
	add_log(tr("%s moves to '%s', where there are empty beds.") % [tr(u.name), settlement_name(to)], "story", [u])
	remember(u, tr("moved to '%s' on Day %d") % [settlement_name(to), day()], 6)
	return u

# ------------------------------------------------------------------ the herd
## The aurochs pens (config/rules.json "herds"): oxen per pen, food eaten per ox per second
## (more in winter: no grazing), milk per cared-for ox, days until untended care runs out.
var OX_PER_PEN: int = int(RULES["herds"]["per_pen"])
var OX_EAT: float = float(RULES["herds"]["eat"])
var OX_MILK: float = float(RULES["herds"]["milk"])
var CARE_DECAY: float = 100.0 / (D.DAY_LEN * float(RULES["herds"]["care_days"]))
var TEND_TIME: float = float(RULES["herds"]["tend_time"])

func pens() -> Array:
	return built_of("aurochs_pen")

func ox_cap() -> int: return pens().size() * (OX_PER_PEN + int(ranks.amount("big_pens", "add", 0.0))) # (a Master forager: bigger pens)
func oxen_working() -> bool: return oxen > 0 and ox_care > 0.0

## Oxen eat, give milk, need tending, and are lent to the gatherers working furthest out.
func _herd(dt: float) -> void:
	var cap := ox_cap()
	if oxen > cap: oxen = cap # a pen was lost
	if oxen > 0:
		var need: float = OX_EAT * oxen * (float(RULES["herds"]["winter_eat"]) if hz.winter() else 1.0) * dt
		if stock["food"] >= need:
			stock["food"] -= need
			note_food("out", "oxen", need)
			ox_hunger = 0.0
		else:
			stock["food"] = 0.0
			ox_hunger += dt
			if ox_hunger > D.DAY_LEN: # a day without fodder: one goes to the pot
				ox_hunger = 0.0
				oxen -= 1
				stock["food"] += 20
				note_food("in", "pens", 20.0)
				alert(tr("With nothing left to feed them, the tribe slaughters an ox (+20 food)."), D.VILLAGE, "warn")
		if ox_care > 0:
			var milk: float = OX_MILK * oxen * hz.food_mult("aurochs_pen") * dt
			stock["food"] += milk
			note_food("in", "pens", milk)
		ox_care = maxf(0.0, ox_care - CARE_DECAY * dt)
		if ox_care <= 0:
			ox_neglect += dt
			if ox_neglect > D.DAY_LEN:
				ox_neglect = 0.0
				oxen -= 1
				alert(tr("Untended, an ox breaks out of the pen and is gone."), pens()[0].pos if cap > 0 else D.VILLAGE, "warn")
		else:
			ox_neglect = 0.0
	# a new calf at dawn, if there is room, food and care
	if day() != last_herd_day and not rest_time() and is_day_part("morning"):
		last_herd_day = day()
		if cap > oxen and oxen > 0 and ox_care >= 50 and stock["food"] >= 30 and ranks.tribe_can("tame"): # (it takes a Proven forager)
			oxen += 1
			add_log(tr("A calf is tamed in the Aurochs Pen. The herd is now %d.") % oxen, "build")
	herd_t -= dt
	if herd_t > 0: return
	herd_t = 2.0
	_lend_oxen()
	if oxen > 0 and ox_care < 50 and not rest_time() and not units.any(func(u): return not u.dead and u.job.get("type", "") == "tend"):
		_send_herder()

func _lend_oxen() -> void:
	var gatherers: Array = units.filter(func(u): return not u.dead and not u.sleeping and u.job.get("type", "") == "gather" and D.home_side(u.pos))
	gatherers.sort_custom(func(a, b): return a.pos.distance_to(D.VILLAGE) > b.pos.distance_to(D.VILLAGE))
	var n: int = oxen if oxen_working() else 0
	for u in units: u.ox = false
	for u in gatherers.slice(0, n): u.ox = true

func _send_herder() -> void:
	var ps := pens()
	if ps.is_empty(): return
	var best := _nearest_spare(ps[0].pos, INF)
	for u in living(): # a herder goes first, if one is free
		if careers.is_preferred(u, "tend") and spare_hand(u) >= 0:
			best = u
			break
	if best == null: return
	set_aside(best)
	set_job(best, {"type": "tend", "pen_id": ps[0].id, "t": 0.0})

func _do_tend(u: E.Unit, j: Dictionary, dt: float) -> void:
	var pen := struct_by_id(j["pen_id"])
	if pen == null or not pen.built or oxen <= 0:
		end_errand(u)
		return
	if not approach(u, pen.pos + Vector2(cos(u.id) * 34, sin(u.id) * 20), 8, dt):
		u.act = "Walking to the oxen"
		return
	u.act = "Tending the oxen"
	j["t"] += dt
	if j["t"] >= TEND_TIME:
		ox_care = 100.0
		gain_xp(u, "forage", 2.0)
		evo.practice(u, "hunt", 1.0)
		end_errand(u) # back to what they were doing

# ------------------------------------------------------------------ worked fields
## How many people are working structure `s` (a field or a dock) right now.
func field_hands(s: E.Structure) -> int: return int(_field_hands().get(s.id, 0))

## Structure id -> people working it: counted once a tick (a _cache; the Steward asks for
## every idle person and every field), kept up as assign_field() sends people, and counted
## afresh outside a tick.
var _cache_fields := {}
var _cache_fields_t := -1.0
func _field_hands() -> Dictionary:
	if _cache_fields_t != time or not _cache_in_tick:
		_cache_fields_t = time
		_cache_fields = {}
		for u in units:
			if not u.dead and u.job.get("type", "") == "field":
				var id := int(u.job.get("struct_id", -1))
				_cache_fields[id] = int(_cache_fields.get(id, 0)) + 1
	return _cache_fields

## Whether working `s` gives anything now (built, ours, worked, and something grows: no field work in winter).
func field_yields(s: E.Structure) -> bool:
	return s.built and ours(s) and not s.reno and D.STRUCTURES[s.type].has("worked") and hz.food_mult(s.type) * nat.food_mult(s) > 0.05

## The nearest field or dock of `types` ([] = any worked type) within `reach` of `at`, on
## `at`'s side of the water, that yields now and has a free place; null if none.
var WORKED_TYPES: Array = D.STRUCTURES.keys().filter(func(k): return D.STRUCTURES[k].has("worked")) # (structures.json `worked`)
## The worked buildings that grow `crop` (structures.json worked.crops; "food" for any).
func crop_types(crop: String) -> Array:
	if crop == "food": return WORKED_TYPES
	return WORKED_TYPES.filter(func(k): return D.STRUCTURES[k]["worked"].get("crops", {}).has(crop))
func free_field(at: Vector2, reach: float, types: Array = []) -> E.Structure:
	var best: E.Structure = null
	for t in (WORKED_TYPES if types.is_empty() else types):
		for s in built_of(t): # (our built ones of the type, indexed once a tick)
			if s.pos.distance_to(at) > reach or not field_yields(s) or not D.same_side(s.pos, at): continue
			if field_hands(s) >= int(D.STRUCTURES[s.type]["worked"]["hands"]): continue
			if best == null or s.pos.distance_to(at) < best.pos.distance_to(at): best = s
	return best

## Send u to work field (or dock) `s`: the game master's verb as much as the Steward's.
func assign_field(u: E.Unit, s: E.Structure, key := "", crop := "food") -> void:
	var fh := _field_hands()
	var slot := int(fh.get(s.id, 0))
	var j := {"type": "field", "struct_id": s.id, "slot": slot}
	if crop != "food" and D.STRUCTURES[s.type]["worked"].get("crops", {}).has(crop): j["crop"] = crop # (flax and the like: structures.json worked.crops)
	set_job(u, j, key)
	fh[s.id] = slot + 1 # (the next one asked this tick sees the place taken)

func _do_field(u: E.Unit, j: Dictionary, dt: float) -> void:
	var s := struct_by_id(int(j.get("struct_id", -1)))
	if s == null or not field_yields(s):
		set_job(u, {}) # (gone, or nothing grows now: free for other work)
		return
	var w: Dictionary = D.STRUCTURES[s.type]["worked"]
	var crop := str(j.get("crop", "food"))
	var cw: Dictionary = w.get("crops", {}).get(crop, {}) if crop != "food" else w
	var r := struct_r(s)
	var spot := s.pos + Vector2.from_angle(int(j.get("slot", 0)) * 2.1 + u.id * 0.37) * r * 0.55
	if not approach(u, spot, 6, dt):
		u.act = "Walking to work"
		return
	u.act = str(cw.get("act", w["act"]))
	u.doing = str(cw.get("doing", w["doing"]))
	var rate := float(cw.get("rate", w["food"]) if crop != "food" else w["food"]) * skill_mult(u.lv("forage")) * soc.tool_mult_for(u, "food") * soc.known_mult(u, "field") * work_mul(u)
	var got: float = rate * dt * (1.3 if evo.has_trad("harvest_festival") else 1.0) * hz.food_mult(s.type) * nat.food_mult(s) * inv.mul("yield", s.type)
	if crop == "food":
		stock["food"] += got
		note_food("in", "field:" + s.type, got)
	else:
		give({crop: got})
	soc.note_yield(crop, got)
	gain_xp(u, "forage", dt * 0.1)
	evo.practice(u, str(w.get("practice", "berry")), dt)

# ------------------------------------------------------------------ burials
var BURY_RANGE: float = float(RULES["burial"]["range"]) # bodies further out than this are lost to the wild after a day
var GRAVE_DIG: float = float(RULES["burial"]["dig"])

func burial_ground() -> E.Structure:
	for s in our_built():
		if s.type == "burial_ground": return s
	return null

## A quiet spot at the edge of the village, clear of everything else.
func _found_burial_ground() -> E.Structure:
	var spot: Vector2 = D.VILLAGE + Vector2(-300, 220)
	var found := false
	for r in [300.0, 380.0, 460.0]:
		for k in 16:
			var p: Vector2 = D.VILLAGE + Vector2.from_angle(2.4 + k * TAU / 16) * r
			if D.in_river(p) or not D.home_side(p) or p.x < 80 or p.y < 80 or p.y > D.H - 80: continue
			if structures.any(func(s): return (walls.dist(s, p) < 60.0) if s.a != s.b else s.pos.distance_to(p) < D.STRUCTURES[s.type]["r"] + 60): continue
			if nodes.any(func(n): return n.kind in ["tree", "boulder", "bush"] and n.pos.distance_to(p) < 85): continue
			spot = p
			found = true
			break
		if found: break
	var s := add_structure("burial_ground", spot, true)
	add_log(tr("The tribe lays out a burial ground at the edge of the village."), "story")
	return s

func grave_slot(bg: E.Structure, i: int) -> Vector2:
	var col: int = [2, 1, 3, 0, 4][i % 5] # fill each row from the middle out
	var row := i / 5
	# rows run along the screen's horizontal (world (1,-1)), new rows step towards the viewer
	return bg.pos + Vector2(1, -1) * ((col - 2) * 14.0 + (row % 2) * 5.0) + Vector2(1, 1) * (row * 13.0 - 2.0)

## The next free place in the burial ground: the first slot round the fire that neither a
## grave nor another carrier holds (an interrupted carrier may leave a gap, so the count
## of graves alone does not say which slot is next).
func _bury_slot(bg: E.Structure, u: E.Unit) -> Vector2:
	var used := {} # the places already spoken for
	for g in bg.graves:
		if g.has("pos"): used[g["pos"]] = true
	for o in units:
		if o == u or o.dead: continue
		var oj: Dictionary = o.job
		if oj.get("type", "") == "bury" and oj.has("slot"): used[oj["slot"]] = true
	var i: int = bg.graves.size()
	while used.has(grave_slot(bg, i)): i += 1
	return grave_slot(bg, i)

## Every second: see that each body is fetched, carried home and buried.
func _burials(dt: float) -> void:
	bury_t -= dt
	if bury_t > 0: return
	bury_t = 1.0
	for b in units:
		if not b.dead or b.buried: continue
		var bg := burial_ground()
		if bg == null: bg = _found_burial_ground()
		if b.carrier_id >= 0:
			var c := unit_by_id(b.carrier_id)
			if c == null or c.dead or c.job.get("type", "") != "bury" or c.job.get("body_id", -1) != b.id: b.carrier_id = -1
			else: continue
		if b.pos.distance_to(bg.pos) > BURY_RANGE:
			if time - b.fell_t > D.DAY_LEN:
				b.buried = true
				bg.graves.append({"id": b.id, "name": b.name, "day": day(), "lost": true, "pos": grave_slot(bg, bg.graves.size())})
				add_log(tr("%s's body was never found. A stone at the burial ground keeps their name.") % tr(b.name), "story", [b])
			continue
		if rest_time() or not active_predators_near(b.pos, 400).is_empty(): continue
		var best := _nearest_spare(b.pos, BURY_RANGE)
		if best == null: continue
		set_aside(best)
		set_job(best, {"type": "bury", "body_id": b.id, "phase": "fetch", "t": 0.0})
		b.carrier_id = best.id
		popup(best.pos + Vector2(0, -30), tr("%s goes to fetch %s") % [tr(best.name), tr(b.name)], Color("#d8d0e8"))

func _do_bury(u: E.Unit, j: Dictionary, dt: float) -> void:
	var b := unit_by_id(j["body_id"])
	var bg := burial_ground()
	if b == null or b.buried or bg == null:
		end_errand(u)
		return
	match j["phase"]:
		"fetch":
			u.act = "Fetching the body of " + b.name
			if approach(u, b.pos, 10, dt):
				j["phase"] = "carry"
				j["slot"] = _bury_slot(bg, u)
				u.path.clear()
				u.dest = null
		"carry":
			u.act = "Carrying the body of " + b.name
			var slot: Vector2 = j["slot"]
			if u.pos.distance_to(slot) <= 14:
				j["phase"] = "dig"
				u.path.clear()
			else:
				go_to(u, slot)
				step_move(u, dt, unit_speed(u) * 0.7)
			b.pos = u.pos + Vector2(1, 1) # across the bearer's shoulders (drawn raised; just in front, so it draws over them)
		"dig":
			u.act = "Burying " + b.name
			j["t"] += dt
			if j["t"] >= GRAVE_DIG:
				b.buried = true
				b.carrier_id = -1
				b.pos = j["slot"]
				bg.graves.append({"id": b.id, "name": b.name, "day": day(), "lost": false, "pos": j["slot"]})
				remember(u, tr("buried %s on Day %d") % [tr(b.name), day()], 6, "burial", [b])
				add_log(tr("%s is laid to rest in the burial ground.") % tr(b.name), "story", [b])
				popup(bg.pos + Vector2(0, -40), tr("%s is laid to rest") % tr(b.name), Color("#d8d0e8"), true)
				add_devotion(1.0)
				evo.drift("spiritual", 1.0)
				end_errand(u)

## Put the current work aside, to come back to with end_errand(). What was set aside first
## wins (a meal on top of an errand doesn't make the errand forgotten), and idle acts, flights
## and reactions are not worth coming back to. Every interruption goes through here.
func set_aside(u: E.Unit) -> void:
	if not u.resume_job.is_empty() or u.job.is_empty(): return
	if u.job.get("type", "") == "life" or u.job.get("react", false) or u.job.get("flee", false): return
	u.resume_job = u.job
	u.resume_key = u.job_key
	u.resume_t = u.job_t

func end_errand(u: E.Unit) -> void:
	if not u.resume_job.is_empty():
		var rj := u.resume_job
		u.resume_job = {}
		set_job(u, rj, u.resume_key)
		u.job_t = u.resume_t
	else:
		set_job(u, {})

# ------------------------------------------------------------------ night rest
var SHELTERS: Array = D.STRUCTURES.keys().filter(func(k): return int(D.STRUCTURES[k].get("cap", 0)) > 0) # everything that houses people (structures.json `cap`: huts, the longhouse, the granary)
var BED_FAR: float = float(RULES["beds"]["far"]) # further than this from a bed, people camp where they are

## Sleeping hours: a little inside the dark part of the day.
func rest_time() -> bool: return is_day_part("night")

## Start of tonight's rest (orders given after this keep people up).
func night_start() -> float:
	var base := floorf(time / D.DAY_LEN) * D.DAY_LEN
	var from := float(day_part("night")[0])
	if day_frac() < from: base -= D.DAY_LEN
	return base + D.DAY_LEN * from

## Indoors: asleep in a hut, or at work inside one (a craft at home, society.gd, or an
## indoor idle chore, life.json `inside`): hidden, sheltered from the cold and the weather,
## out of a beast's reach.
func in_hut(u: E.Unit) -> bool: return (u.sleeping and u.bed_id >= 0) or u.inside >= 0

## The house `u` works indoors in: their own bed's building if it still stands and is ours,
## else the nearest of our shelters to their home (null if the tribe has none to spare).
func own_hut(u: E.Unit) -> E.Structure:
	var hut = struct_by_id(u.bed_id) if u.bed_id >= 0 else null
	if hut != null and hut.built and ours(hut): return hut
	var best: E.Structure = null
	var best_d := INF
	for t in SHELTERS:
		for s in built_of(t):
			if not ours(s): continue
			var d: float = s.pos.distance_to(u.home)
			if d < best_d:
				best_d = d
				best = s
	return best

## Is something stirring that should rouse the camp? Beasts or raiders at the village (the
## War Chief's range), someone hurt in a fight, or the river flooding. A pack prowling the
## woods does not count: people in huts are safe from it, and outdoor sleepers watch for
## themselves (`_night_rest`).
func _danger_near() -> bool:
	var nw: Dictionary = react.C.get("night_watch", {})
	if time - flags.get("flood_active", -99.0) < float(nw.get("flood_recent", 20)) or nat.alarm(): return true
	if not active_predators_near(D.VILLAGE, float(nw.get("beasts_at_village", 500))).is_empty(): return true
	for u in units:
		if not u.dead and time - u.last_hit_t < float(nw.get("hit_recent", 4)) and u.attacker_id >= 0: return true
	return false

func _night_watch() -> void:
	var rest := rest_time()
	if rest and not was_rest_time: add_log(tr("Night falls. The tribe lies down to sleep."), "info")
	was_rest_time = rest
	if not rest:
		night_alarm = false
		return
	if _danger_near(): alarm_until = time + float(react.C.get("night_watch", {}).get("alarm", 6))
	var alarm := time < alarm_until
	if alarm and not night_alarm and units.any(func(u): return u.sleeping):
		add_log(tr("Danger in the night! The camp is roused."), "danger")
		popup(D.VILLAGE + Vector2(0, -60), tr("The camp wakes!"), Color("#ff9b7a"), true)
	night_alarm = alarm

func _at_war(u: E.Unit) -> bool:
	if u.role != "contract": return false
	var c = contracts.by_id(u.contract_id)
	return c != null and c.kind == "war" and contracts.is_running(c)

## Peaceful Task Contracts stop their clocks while the camp sleeps (an alarm restarts them).
func camp_asleep() -> bool:
	return rest_time() and not night_alarm

## Nothing stirs and everyone is in bed: the night can pass quickly (main.gd fast-forwards).
func night_ff() -> bool:
	if not camp_asleep() or paused: return false
	if contracts.list.any(func(c): return c.kind == "war" and contracts.is_running(c)): return false
	for u in units:
		if not u.dead and not u.sleeping: return false
	return true

func wake(u: E.Unit) -> void:
	if u.sleeping or u.bed_pos != null:
		u.path.clear()
		u.dest = null
	u.sleeping = false
	_bed_left(u)
	u.bed_id = -1
	u.bed_pos = null

## People with no orders from tonight go to bed (a hut, else beside a fire, else wherever
## they are) and sleep until dawn, unless an alarm wakes them. The job they had waits.
## Returns true while the unit is resting (its job is not run).
func _night_rest(u: E.Unit, dt: float) -> bool:
	if not _cache_parts_on: return _night_rest_raw(u, dt)
	var t0 := Time.get_ticks_usec()
	var r = _night_rest_raw(u, dt)
	part("  of people: _night_rest", Time.get_ticks_usec() - t0)
	return r

func _night_rest_raw(u: E.Unit, dt: float) -> bool:
	var jt: String = u.job.get("type", "")
	# Contract crews and envoys camp for the night too (their jobs are re-issued by the
	# executor, so job_t says nothing about them); only a war party presses on.
	# During an alarm nobody goes back to the day's work: fighters get attack orders (War
	# Chief, self-defence), people in huts shelter inside, people outdoors keep watch.
	var crew: bool = u.role != ""
	var duty: bool = jt == "attack" or jt == "bury" or u.job.get("flee", false) or u.job.get("react", false) \
		or (crew and _at_war(u)) or (not crew and not u.job.is_empty() and u.job_t >= night_start() and not work_kind(u) in RULES["beds"].get("day_only", []))
	if jt == "shelter": return false # (hiding: the reaction keeps them in the hut)
	if not rest_time() or duty:
		if u.sleeping and not duty: life.woke(u) # (dawn: a moment to stretch)
		if u.sleeping or u.bed_pos != null: wake(u)
		return false
	if u.bed_pos == null: pick_bed(u)
	u.inside = -1 # (out of the workshop: a craft or indoor chore set aside for the night is not being worked)
	var outdoors: bool = u.bed_id < 0
	if outdoors and D.river_dist(u.bed_pos) < wet_reach() - 10.0: # the water is rising: move the bed out
		u.sleeping = false
		u.bed_pos = dry_spot(u.bed_pos)
	var danger: bool = night_alarm or (outdoors and not active_predators_near(u.pos, float(react.C.get("night_watch", {}).get("outdoor_beasts", 300))).is_empty())
	if u.sleeping:
		if danger and outdoors:
			u.sleeping = false
			u.act = "Keeping watch"
		elif not outdoors:
			u.act = "Sheltering in a hut" if danger else "Sleeping in a hut"
		else:
			u.act = "Sleeping"
		return true
	if approach(u, u.bed_pos, 5, dt):
		u.path.clear()
		u.dest = null
		if danger and outdoors: u.act = "Keeping watch"
		else: u.sleeping = true
	else:
		u.act = "Going to sleep"
	return true

## What kind of work someone is doing, for rules that care: the job type, or "renovate"
## for building work on a structure being renovated or upgraded.
func work_kind(u: E.Unit) -> String:
	var jt: String = u.job.get("type", "")
	if jt == "build":
		var s := struct_by_id(u.job.get("struct_id", -1))
		if s and s.reno: return "renovate"
	return jt

## The work a person is at for the tribe list (rules.json work_groups): the group's id, looking
## past a meal, an idle act or a pastime to the work set aside for it; "idle" if none.
func work_group(u: E.Unit) -> String:
	var W: Dictionary = RULES["work_groups"]
	var j: Dictionary = u.job
	if j.is_empty() or j.get("type", "") in W["set_aside"] or j.get("leisure", false): j = u.resume_job
	if j.is_empty() or j.get("leisure", false): return str(W["idle"]["id"])
	var jt: String = j.get("type", "")
	var key := jt + ":" + str(j.get("res", "")) if jt == "gather" else jt
	for g in W["groups"]:
		if key in g["jobs"] or jt in g["jobs"]: return str(g["id"])
	return str(W["idle"]["id"])

## Where `u` sleeps tonight. Their bed is their home (u.home_id), the same every night: they
## choose one only when they have none, it is gone, they have moved to another settlement, or
## their family has room in a home of its own there (see home_for()). They walk home from
## wherever they are, over a ford if need be, when the walk is shorter than BED_FAR or the
## home is in the settlement they are at; not across a river in flood but by a bridge.
## Further, they sleep by a fire or camp; they never take another's bed for the night.
func pick_bed(u: E.Unit) -> void:
	var h := home_for(u)
	_bed_left(u)
	if h and _can_walk_home(u, h):
		u.bed_id = h.id
		_bed_taken(u)
		u.bed_pos = h.pos + Vector2(0, 6)
		return
	u.bed_id = -1
	var bank := D.region_at(u.pos)
	var fire := nearest_serving("sleep", u.pos)
	if fire and D.region_at(fire.pos) == bank and fire.pos.distance_to(u.pos) < BED_FAR:
		var a := float(u.id) * 2.39996 # golden angle: spread the sleepers round the fire
		u.bed_pos = dry_spot(fire.pos + Vector2(cos(a), sin(a)) * (34.0 + float(u.id % 3) * 12.0))
	else:
		u.bed_pos = dry_spot(u.pos) # camp in the open, but not at the water's edge

func _can_walk_home(u: E.Unit, h: E.Structure) -> bool:
	if nat.flooding() and not D.dry_way(u.pos, h.pos): return false
	if settlement_of(h.pos) == settlement_of(u.pos) and settlement_of(u.pos).distance_to(u.pos) < BED_FAR: return true
	return D.route_len(u.pos, h.pos, nat.flooding()) < BED_FAR

## The home `u` lives in (u.home_id), kept while it stands in the settlement they call home
## (u.home); without one, the first with room there: their family's own home, else the one
## nearest the settlement's heart, nobody's before another family's. A person whose home is not
## their family's moves into the family's when it has room. null: no room anywhere.
func home_for(u: E.Unit) -> E.Structure:
	var town: Vector2 = settlement_of(u.home)
	var h := struct_by_id(u.home_id) if u.home_id >= 0 else null
	var fid: int = u.family_id
	if h and not (h.built and ours(h) and h.type in SHELTERS and settlement_of(h.pos) == town): h = null
	if h and (fid < 0 or h.household == fid): return h
	var lives := homes_taken()
	var best: E.Structure = null
	var best_k := INF
	for s in our_built():
		if not s.type in SHELTERS or s == h or settlement_of(s.pos) != town: continue
		if int(lives.get(s.id, 0)) >= int(D.STRUCTURES[s.type]["cap"]): continue
		var mine: bool = fid >= 0 and s.household == fid
		if h and not mine: continue # (housed already: only their family's own home draws them)
		var k: float = (0.0 if mine else 1e6 if s.household < 0 else 2e6) + s.pos.distance_to(town) # (theirs, nobody's, another's; then the nearest)
		if k < best_k:
			best = s
			best_k = k
	if best == null: return h
	if h and lives.has(h.id): lives[h.id] = int(lives[h.id]) - 1
	u.home_id = best.id
	lives[best.id] = int(lives.get(best.id, 0)) + 1
	return best

## Where `u`'s day starts and ends: their house (u.home_id) while it stands in the
## settlement they call home, else that settlement (u.home). Work is sought round it.
func home_spot(u: E.Unit) -> Vector2:
	var h := struct_by_id(u.home_id) if u.home_id >= 0 else null
	if h and h.built and ours(h) and settlement_of(h.pos) == settlement_of(u.home): return h.pos
	return u.home

## How many live in each home (u.home_id), by its id; counted once a tick and kept up as
## home_for() houses people. A _cache.
var _cache_homes := {}
var _cache_homes_key: Array = []
func homes_taken() -> Dictionary:
	var lv: Array = living()
	if not _lists_hold() or _cache_homes_key.size() != 2 or _cache_homes_key[0] != _cache_serial or _cache_homes_key[1] != _cache_living_key:
		_cache_homes = {}
		for o in lv:
			if o.home_id >= 0: _cache_homes[o.home_id] = int(_cache_homes.get(o.home_id, 0)) + 1
		_cache_homes_key = [_cache_serial, _cache_living_key]
	return _cache_homes

## The beds taken: hut id -> how many of the living sleep in it. Counted once a tick, and kept
## up as people pick a bed and wake (pick_bed(), wake()): everyone used to count the sleepers
## of every hut when they lay down, a town's nightfall in huts x people. A _cache.
var _cache_beds := {}
var _cache_beds_key: Array = [] # [tick, the living list's key] when they were counted
func beds_taken() -> Dictionary:
	var lv: Array = living()
	if not _lists_hold() or _cache_beds_key.size() != 2 or _cache_beds_key[0] != _cache_serial or _cache_beds_key[1] != _cache_living_key:
		_cache_beds = {}
		for u in lv:
			if u.bed_id >= 0: _cache_beds[u.bed_id] = int(_cache_beds.get(u.bed_id, 0)) + 1
		_cache_beds_key = [_cache_serial, _cache_living_key]
	return _cache_beds
func _beds_current() -> bool:
	return _cache_beds_key.size() == 2 and _cache_beds_key[0] == _cache_serial and _cache_beds_key[1] == _cache_living_key
## `u` gives up the bed they had (before u.bed_id changes).
func _bed_left(u: E.Unit) -> void:
	if u.bed_id >= 0 and _beds_current() and _cache_beds.has(u.bed_id): _cache_beds[u.bed_id] = int(_cache_beds[u.bed_id]) - 1
## `u` takes the bed u.bed_id names (after it is set).
func _bed_taken(u: E.Unit) -> void:
	if u.bed_id >= 0 and _beds_current(): _cache_beds[u.bed_id] = int(_cache_beds.get(u.bed_id, 0)) + 1

## How far from a river's centreline the ground is wet: the river, a margin of bank, and
## the spring flood while it is up.
func wet_reach() -> float:
	return maxf(nat.flood_half(), D.RIVER_HALF) + 40.0

## A spot near p that is out of the water's reach (on the same side of the river), for
## sleeping in the open.
func dry_spot(p: Vector2) -> Vector2:
	var reach := wet_reach()
	var info := D.river_info(p)
	if info["d"] >= reach or info["n"] == Vector2.ZERO: return p
	var out: Vector2 = info["c"] + info["n"] * (reach + 10.0)
	return out if D.region_at(out) == D.region_at(p) else p

func unit_idle(u: E.Unit, dt: float) -> void:
	if not _cache_parts_on:
		_unit_idle_raw(u, dt)
		return
	var t0 := Time.get_ticks_usec()
	_unit_idle_raw(u, dt)
	part("  of people: unit_idle (decide)", Time.get_ticks_usec() - t0)

func _unit_idle_raw(u: E.Unit, dt: float) -> void:
	if careers.self_work(u): return # (someone with a trade goes to it by themselves)
	if soc.self_work(u): return # (no Steward to place them: they choose their own work by the one rule)
	if life.on and u.role == "" and D.same_side(u.pos, u.home): # (the idle acts of config/life.json)
		life.idle(u, dt)
		return
	u.act = "Resting (sick)" if u.sick > 0 else "Idle"
	if u.has_trait("devout") and u.role != "contract" and D.same_side(u.pos, u.home):
		u.idle_t += dt
		if u.idle_t > 4:
			u.idle_t = 0
			assign_ritual(u, u.home + Vector2(randf_range(-40, 40), randf_range(-50, -20)))
			give_shift(u)
			u.job["leisure"] = true # (a devout pastime: the Steward may call them to work)
			jobs_changed(u)
		return
	u.idle_t += dt
	if u.idle_t > 5.0:
		u.idle_t = 0.0
		if folk.can_art(u):
			folk.start_art(u)
			u.job["leisure"] = true
			jobs_changed(u)
			return
	u.wander_t -= dt
	if u.wander_t <= 0:
		u.wander_t = randf_range(3, 7)
		u.wander_to = u.home + Vector2(randf_range(-80, 80), randf_range(-70, 70))
		u.path.clear()
		u.dest = null
	if u.wander_to != null and u.pos.distance_to(u.wander_to) > 4:
		go_to(u, u.wander_to)
		step_move(u, dt, unit_speed(u) * 0.4)

## `warm_at`: as update_unit()'s.
func unit_needs(u: E.Unit, dt: float, warm_at := -1) -> void:
	var sv: Dictionary = RULES["survival"]
	var drain: float = float(sv["hunger_rate"]) * (float(sv["gluttonous"]) if u.has_trait("gluttonous") else 1.0) * (float(sv["shared_hearth"]) if evo.has_trad("shared_hearth") else 1.0) * hz.hunger_mult() * inv.mul("hunger") * soc.hunger_mult()
	u.hunger -= drain * dt * (float(sv["child_hunger"]) if u.role == "child" else 1.0) + u.walked * WALK_HUNGER # long walks to work cost food
	u.walked = 0.0
	if u.hunger < float(sv["eat_below"]) and stock["food"] >= 1:
		var bite := minf(stock["food"], float(sv["meal"]))
		stock["food"] -= bite # a day's eating is a real cost: winter needs stores
		note_food("out", "eaten", bite)
		evo.drift("ranked", -0.15) # meals from the common store
		u.hunger = minf(100, u.hunger + (float(sv["meal_fill"]) + inv.add("meal"))) # (the fill as one number: the same sum to the last bit)
	if u.hunger <= 0:
		u.hunger = 0
		hurt_unit(u, float(sv["starving_damage"]) * dt, null)
	var warm := near_warmth(u) if warm_at < 0 else (in_hut(u) or (not out_of_fuel() and warm_at == 1))
	if warm and night_amt > 0.5: evo.practice(u, "hearth", dt)
	var cold := hz.cold_rate(u, warm)
	var hl: Dictionary = RULES["healing"]
	if u.sick > 0:
		if knows_find("willow") and time > u.herb_t and spend({"herbs": 1}):
			u.herb_t = time + float(hl["herb_secs"])
			popup(u.pos + Vector2(0, -30), tr("Willow-bark tea"), Color("#b6f28a"))
		u.sick -= hz.heal_rate(u, warm) * inv.sick_mult() * dt
		if u.sick <= 0:
			u.sick = 0.0
			u.immune_t = time + D.DAY_LEN * 2
			popup(u.pos + Vector2(0, -30), tr("Recovered"), Color("#b6f28a"))
		elif u.hp > u.max_hp * (0.0 if u.hunger < float(hl["fever_hungry"]) or hz.winter() else float(hl["fever_floor"])):
			hurt_unit(u, float(hl["fever"]) * dt, null) # fever
	if cold > 0 and (cold_kill() or u.hp > u.max_hp * float(hl["cold_floor"])):
		hurt_unit(u, cold * dt, null)
		if u.hp < u.max_hp * float(hl["freezing_warn"]) and cold_kill() and fmod(time, 6.0) < dt:
			popup(u.pos + Vector2(0, -30), tr("Freezing!"), Color("#a8d8ff"))
	elif u.hunger > float(hl["fed_above"]) and u.sick <= 0 and time - u.last_hit_t > float(hl["calm_secs"]):
		if knows_find("yarrow") and u.hp < u.max_hp * float(hl["poultice_below"]) and time > u.salve_t and u.pos.distance_to(D.VILLAGE) < float(hl["poultice_reach"]) and spend({"herbs": 1}):
			u.salve_t = time + float(hl["herb_secs"])
			popup(u.pos + Vector2(0, -30), tr("Yarrow poultice"), Color("#b6f28a"))
		u.hp = minf(u.max_hp, u.hp + float(hl["warm"] if warm else hl["cold"]) * (float(hl["poultice"]) if time < u.salve_t else 1.0) * inv.heal_mult() * dt)

func hurt_unit(u: E.Unit, dmg: float, attacker) -> void:
	if u.dead: return
	soc.note_hurt(u, dmg) # (the risk of the work they were at: society.gd risk)
	u.hp -= dmg
	if attacker:
		u.last_hit_t = time
		u.attacker_id = attacker.id
	if battle.went_down(u): return # (in a battle with wounds on: down, not dead, battle.gd)
	if u.hp <= 0: kill_unit(u, attacker)

## Someone has left the living (died or left the tribe): the lists made from them
## (living(), people_of(), beds_taken()...) are made again, within the tick too. Call it in
## the same step as setting u.dead.
func note_gone() -> void:
	_cache_gone += 1

func kill_unit(u: E.Unit, killer) -> void:
	director.note("death")
	danger.note("killed", u.pos, killer, u)
	battle.on_fall(u, killer)
	u.dead = true
	note_gone() # (living() makes its list again)
	u.hp = 0
	slot_drop(u) # (the place their job holds at a node, given up)
	u.job = {}
	u.fell_t = time
	wake(u)
	var cause: String = (tr("slain by a %s") % tr(killer.name)) if killer else (cause_hint if cause_hint != "" else tr("lost to hunger and cold"))
	u.death_cause = cause
	folk.on_death()
	life.on_death(u)
	add_log(tr("%s has fallen - %s.") % [tr(u.name), cause], "danger", [u])
	popup(u.pos + Vector2(0, -30), tr("%s has fallen") % tr(u.name), Color("#ff6b6b"), true)
	if not (killer is E.Predator and killer.clan != ""): # (a clan's killing is remembered by rivals.on_villager_killed)
		for o in units:
			if not o.dead and o != u and o.pos.distance_to(u.pos) < 300:
				remember(o, tr("witnessed %s %s on Day %d") % [tr(u.name), cause, day()], 8, "loss", [u])
	evo.on_death(u)
	rivals.on_villager_killed(u, killer)
	if killer: evo.drift("martial", 1.5)
	if killer is E.Predator: # a predator that made its kill drags it away
		if killer.kind == "wolf":
			for w in predators:
				if w.kind == "wolf" and w.pos.distance_to(killer.pos) < 300: w.fleeing = true
		elif killer.raid and killer.clan == "": # (war bands fight on)
			killer.raid = false
			killer.goal = killer.den
			killer.path = []
	vacate(u)

# ------------------------------------------------------------------ predators
func spawn_predator(p: Vector2, goal: Variant = null) -> E.Predator:
	var pr := E.Predator.new()
	pr.id = uid(); pr.pos = p; pr.goal = goal
	predators.append(pr)
	return pr

func damage_pred(p: E.Predator, dmg: float, u: E.Unit, crit: bool) -> void:
	p.hp -= dmg
	p.hit_t = time
	popup(p.pos + Vector2(randf_range(-8, 8), -20), tr("%s-%d") % [tr("CRIT ") if crit else "", roundi(dmg)], Color("#ffb36b") if crit else Color("#ffd0d0"))
	if battle.went_down(p): return # (in a battle with wounds on: down, not dead, battle.gd)
	if p.hp <= 0 and not p.dead:
		p.dead = true
		danger.slain(p) # (a hunted man-eater is tallied: danger.gd)
		battle.on_fall(p, u)
		if u:
			u.kills += 1
			gain_xp(u, "combat", 18)
			arms.used(u, true)
			ranks.deed(u, "slay_" + ("warrior" if p.clan != "" else p.kind))
			if p.clan != "": # a person, not a beast
				remember(u, tr("struck down a %s on Day %d") % [tr(p.name), day()], 8, "kill")
				add_log(tr("%s struck down a %s!") % [tr(u.name), tr(p.name)], "combat", [u])
			else:
				remember(u, tr("slew a %s on Day %d") % [tr(p.name), day()], 8, "slay")
				add_log(tr("%s slew a %s!") % [tr(u.name), tr(p.name)], "combat", [u])
				life.praise(u, "kill")
				react.trigger("beast_slain", {"at": p.pos, "victim": u})
			evo.drift("martial", 4.0)
		if p.clan != "": rivals.on_rival_killed(p, u)
		else:
			var kill := add_node("carcass", "food", p.pos, 35)
			kill.dead_t = time
	elif (p.kind == "hunter" or p.kind == "trader") and not p.fleeing: # attacked hunters run home and tell their clan
		p.fleeing = true
		rivals.on_hunter_attacked(p)
	elif p.hp < p.max_hp * 0.2 and not p.fleeing and not battle.has(p): # (in a battle, the battle's nerve decides)
		p.fleeing = true
		popup(p.pos + Vector2(0, -30), tr("retreats!"), Color("#ffd0d0"))

func update_predator(p: E.Predator, dt: float) -> void:
	if p.dead or p.fled: return
	p.cd -= dt
	if p.fleeing and p.clan != "": # clan people retreat to their own village
		if not p.homeward:
			p.homeward = true
			p.raid = false
			set_dest(p, p.den)
		if step_move(p, dt, p.spd * 1.05) or p.pos.distance_to(p.den) < 30:
			p.fled = true
			rivals.on_return(p)
		return
	if p.fleeing:
		if p.path.is_empty() or not p.homeward:
			p.homeward = true
			set_dest(p, way_out(p.pos))
			if not p.path.is_empty(): p.path[p.path.size() - 1] = way_out(p.pos, 50.0) # off the map edge
		step_move(p, dt, p.spd * 1.1)
		if p.pos.x >= D.W or p.pos.x <= 0 or p.pos.y >= D.H or p.pos.y <= 0 or p.path.is_empty(): p.fled = true
		return
	if p.band_id >= 0 and war.drive(p, dt): return # (a war band mustering, scouting or waiting: warfare.gd)
	if battle.drive_pred(p, dt): return # (in a battle: stepping back, running, rallying or leaving the field)
	if p.kind == "wolf":
		p.raid_t -= dt
		if p.raid_t <= 0: p.fleeing = true
	elif p.raid:
		p.raid_t -= dt
		if p.raid_t <= 0 and p.clan != "":
			p.fleeing = true # the war band gives up and goes home
			return
		if p.raid_t <= 0:
			p.raid = false
			p.goal = null
			p.path = []
	if p.kind == "warrior" and not p.raid and p.goal == null and not p.guard: # a war band done with its raid
		p.fleeing = true
		return
	if hunt.stalk(p, dt): return # (a saber-tooth stalks someone alone and won't take on a crowd: hunt.gd)
	var prey = null
	var best := 280.0
	var prey_was: int = p.prey_id
	for u in (units_near(p.pos, best) if p.kind != "hunter" and p.kind != "trader" and not hunt.lurks(p) else []): # (the grid: only those within reach; a stalker picks its own: hunt.gd)
		if in_hut(u): continue
		var d: float = u.pos.distance_to(p.pos)
		if p.kind == "wolf" and not _wolf_target(u): continue
		if not battle.may_strike(p, u) or (prey_was != u.id and not battle.room(p, u)): continue # (no chasing the routed past the pursuit's reach; no more than max_on_one on one: battle.gd)
		if d < best and D.same_side(u.pos, p.pos) and (p.den == null or p.raid or u.pos.distance_to(p.den) < 380):
			if walls.active() and walls.crossing(p.pos, u.pos, p) != null: continue # (behind a wall: out of reach, though not out of sight)
			best = d
			prey = u
	if prey == null and guardian and not guardian.dead and guardian.pos.distance_to(p.pos) < 280:
		prey = guardian
	p.prey_id = prey.id if prey is E.Unit else -1
	if prey:
		if prey.pos.distance_to(p.pos) > 20:
			p.path = [prey.pos]
			step_move(p, dt, p.spd)
		if prey.pos.distance_to(p.pos) <= 20 and p.cd <= 0: # (in reach after the step: it strikes in the same moment, as people do)
			p.cd = 1.25
			if prey == guardian:
				p.struck_t = time
				guardian.hp -= p.atk * 0.6
			else: beast_bite(p, prey)
	elif p.goal != null:
		if p.pos.distance_to(p.goal) > 30:
			if p.raid or p.kind == "wolf" or p.kind == "warrior" or p.kind == "trader": # long trips: route over the ford
				if p.path.is_empty(): set_dest(p, p.goal)
			else:
				p.path = [p.goal]
			step_move(p, dt, p.spd * 0.8)
		elif p.kind == "wolf":
			p.goal = D.VILLAGE + Vector2(randf_range(-260, 260), randf_range(-200, 200))
			p.path = []
		elif p.kind == "warrior" and p.raid: # in the camp and nobody to stop them
			rivals.steal(p)
		elif p.kind == "trader" and not p.arrived:
			p.arrived = true
			rivals.trader_arrived(p)
			react.trigger("visitor", {"at": p.pos})
	else:
		p.prowl_t -= dt
		if p.prowl_t <= 0:
			p.prowl_t = randf_range(3, 6)
			var c: Vector2 = p.den if p.den != null else p.pos
			var r := 220.0 if p.den != null else 120.0
			var side := D.region_at(c)
			for k in 4: # somewhere on the same side, clear of the water
				var np := Vector2(clampf(c.x + randf_range(-r, r), 30, D.W - 30), clampf(c.y + randf_range(-r, r), 40, D.H - 40))
				if D.river_dist(np) > D.RIVER_HALF + 80 and D.region_at(np) == side:
					p.path = [np]
					break
		step_move(p, dt, p.spd * 0.35)

## A beast's blow at someone in its reach (its cooldown, the battle's say, the harm), x `mult`
## (a saber-tooth's spring from cover: hunt.gd).
func beast_bite(p: E.Predator, u: E.Unit, mult := 1.0) -> void:
	p.cd = 1.25
	var dmg := p.atk * mult * blow_roll() * armor_mult(unit_def(u)) * battle.blow_mult(p, u)
	battle.on_blow(p, u, dmg)
	blow_on_unit(p, u, dmg)

## Wolves pick off stragglers: never people by a fire, rarely people in a group.
func _wolf_target(u: E.Unit) -> bool:
	if in_hut(u): return false
	if near_warmth(u): return false
	var near := 0
	for o in units_near(u.pos, 120.0): # (the grid with a step's margin, then the live distance: not everyone per wolf)
		if o != u and o.pos.distance_squared_to(u.pos) < 8100.0: near += 1
	return near < 2

## The beasts and raiders about within `r` of `center` that people know of: not a stalker
## creeping up unseen (hunt.hidden: no lookout has called it out).
func active_predators_near(center: Vector2, r: float) -> Array:
	return predators.filter(func(p): return not p.dead and not p.fled and not p.fleeing and p.kind != "hunter" and p.kind != "trader" and p.pos.distance_to(center) < r and not hunt.hidden(p))

func scare_predators(center: Vector2, r: float) -> int:
	var n := 0
	for p in active_predators_near(center, r):
		p.fleeing = true
		n += 1
	return n

func summon_guardian(altar: E.Structure) -> void:
	guardian = E.Guardian.new()
	guardian.id = uid()
	guardian.pos = altar.pos + Vector2(0, -40)
	add_log(tr("The Grand Altar thunders - Yinglong, the winged dragon, answers the tribe's call!"), "story")
	popup(altar.pos + Vector2(0, -60), tr("Yinglong descends!"), Color("#9ff0d0"), true)

func _update_guardian(dt: float) -> void:
	if guardian == null or guardian.dead: return
	var g = guardian
	if g.hp <= 0:
		g.dead = true
		add_log(tr("Yinglong returns to the clouds, wounded."), "story")
		return
	g.cd -= dt
	var target = null
	var best := 900.0
	for p in predators:
		if p.dead or p.fled or p.kind in ["hunter", "trader"]: continue # peaceful clan folk
		var d: float = p.pos.distance_to(g.pos)
		if d < best:
			best = d
			target = p
	if target:
		if best > 30:
			g.path = [target.pos]
			step_move(g, dt, 130)
		elif g.cd <= 0:
			g.cd = 0.9
			damage_pred(target, 22, null, false)
	else:
		g.t += dt
		g.path = [D.VILLAGE + Vector2(cos(g.t * 0.5) * 140, -60 + sin(g.t * 0.5) * 80)]
		step_move(g, dt, 80)

# ------------------------------------------------------------------ world tick
var _cache_in_tick := false
var _cache_serial := 0 # counts ticks: the lists made once a tick (living(), settlements(), our_built()) are keyed to it
## Whether tick() is running (per-tick caches may be used; outside it, look fresh).
func in_tick() -> bool: return _cache_in_tick
## Outside a tick the lists made once a tick (living(), built_of(), our_built()...) are made
## afresh at every call: the HUD or a test may have changed things. A frame's drawing asks for
## every person at a time (who carries a torch), so world_view holds the lists still around its
## sync: made at the first ask, kept until release_lists(). Nothing but drawing runs in between.
var _cache_hold := 0
func hold_lists() -> void: _cache_hold += 1
func release_lists() -> void: _cache_hold = maxi(0, _cache_hold - 1)
func _lists_hold() -> bool: return _cache_in_tick or _cache_hold > 0
## Where the tick goes, by part (tools/bench.gd --parts): off unless `_cache_parts_on`, so
## a game pays one bool check per mark. `_mark(name)` books the time since the last mark
## to `name` (the systems of _tick() in turn); `part(name, us)` books a measured span
## (people by their task; nested spans, named "  of ...", are inside another part).
var _cache_parts_on := false
var _cache_parts := {}
var _cache_mark := 0
func _mark(name: String) -> void:
	var now := Time.get_ticks_usec()
	_cache_parts[name] = _cache_parts.get(name, 0) + now - _cache_mark
	_cache_mark = now
## Books `us` microseconds to the part `name` (see _cache_parts_on).
func part(name: String, us: int) -> void:
	_cache_parts[name] = _cache_parts.get(name, 0) + us
	_cache_parts_n[name] = _cache_parts_n.get(name, 0) + 1
	if us > int(_cache_parts_max.get(name, 0)): _cache_parts_max[name] = us
var _cache_parts_n := {} # part -> how many spans were booked to it
var _cache_parts_max := {} # part -> its longest span (a rare costly one, a breakthrough, swells an average)

func tick(dt: float) -> void:
	_cache_in_tick = true
	_cache_serial += 1
	_tick(dt)
	_cache_in_tick = false

func _tick(dt: float) -> void:
	if _cache_parts_on: _cache_mark = Time.get_ticks_usec()
	time += dt
	ticks_since_llm += 1
	auto.step() # (the automated mode answers what waits, before anything else moves)
	bridges.update(dt) # (a bridge risen or fallen: the crossings laid again before anyone sets out)
	fam.ensure() # (whoever joined since the last tick founds a family)
	fam.update(dt)
	fade_t += dt
	if fade_t >= D.DAY_LEN: # (once a game day: unused skills fade)
		fade_t -= D.DAY_LEN
		fade_skills()
	if storyteller: story.tick(dt) # (a scenario's script is the storyteller's)
	if _cache_parts_on: _mark("story.tick")
	soc.tick(dt)
	mkt.update(dt)
	if _cache_parts_on: _mark("soc.tick (society)")
	_hearths(dt)
	cult.update(dt)
	inv.update(dt)
	if _cache_parts_on: _mark("hearths, culture, inventions")
	var target := maxf(1.0 if is_day_part("dark") else 0.0, nat.darkness())
	night_amt += (target - night_amt) * minf(1.0, dt * 0.8)

	var spoil := spoil_rate()
	var cap := food_cap()
	if stock["food"] > 30:
		var gone: float = (minf(stock["food"], cap) - 30) * spoil * dt
		stock["food"] -= gone
		note_food("out", "spoiled", gone)
	if stock["food"] > cap: # nowhere to keep it: it rots fast
		var rot: float = (stock["food"] - cap) * FOOD_ROT * dt
		stock["food"] -= rot
		note_food("out", "rotted", rot)
		if day() != rot_warn_day:
			rot_warn_day = day()
			alert(tr("The stores are full and food is rotting on the ground. Build a Granary to keep more."), D.VILLAGE, "warn")
	for s in our_built(): # (food and lore from what stands: the list made once a tick)
		var sd: Dictionary = D.STRUCTURES[s.type]
		if sd.has("food"):
			var own: float = float(sd["food"]) * dt * (1.3 if evo.has_trad("harvest_festival") else 1.0) * hz.food_mult(s.type) * nat.food_mult(s) * inv.mul("yield", s.type)
			stock["food"] += own
			var src: String = _cache_idle_src.get(s.type, "")
			if src == "":
				src = "idle:" + s.type
				_cache_idle_src[s.type] = src
			note_food("in", src, own)
		stock["lore"] += sd.get("lore", 0.0) * dt
	stock["lore"] += (0.03 + inv.lore_rate()) * dt
	if _cache_parts_on: _mark("stores and buildings' yield")

	var berry_k: float = hz.berry_mult() * nat.grow_mult() * inv.mul("regrow") # (once per tick, not per node)
	var regrow_k: float = inv.mul("regrow")
	_index_nodes()
	_cache_live_t -= dt
	if _cache_live_t <= 0.0: # (a tree that became a stump a moment ago can wait a second to start regrowing)
		_cache_live_t = 1.0
		_cache_live = nodes.filter(func(n): return n.kind != "tree" and n.kind != "boulder")
	var winter: bool = hz.winter()
	var half: float = nat.flood_half() # (the spring flood swells the river: the same for every deer this tick)
	for n in _cache_live:
		var fd = D.FINDS.get(n.kind) # (null for what isn't a find: no empty dictionary made per node)
		if fd != null and not fd.is_empty(): # any find, the base game's or a culture's, grows back by its own "regrow"
			if float(fd["regrow"]) > 0.0 and (fd["winter"] or not winter): n.amount = minf(n.max_amount, n.amount + float(fd["regrow"]) * dt)
			continue
		match n.kind:
			"carcass": _rot(n, dt, winter)
			"bush":
				n.amount = minf(n.max_amount, n.amount + n.regrow * dt * berry_k)
			"stump", "burnt":
				n.regrow_t -= dt * regrow_k
				if n.regrow_t <= 0:
					n.kind = "tree"
					n.amount = n.max_amount
			"deer":
				var info: Dictionary = D.river_info(n.pos) if half > D.RIVER_HALF else {}
				var fleeing: bool = not info.is_empty() and info["d"] < half + 15.0
				if fleeing: # the water is rising around it: bound away from the river
					n.vel = info["n"] * 45.0
					n.wander_t = 1.0
				else:
					n.wander_t -= dt
					if n.wander_t <= 0:
						n.wander_t = randf_range(2, 5)
						n.vel = Vector2.from_angle(randf() * TAU) * 14
				var np: Vector2 = n.pos + n.vel * dt
				var dry: bool = fleeing or half <= D.RIVER_HALF or D.river_dist(np) >= half + 15.0
				if dry and not D.in_river(np) and D.region_at(np) == n.bank and np.x > 20 and np.x < D.W - 20 and np.y > 20 and np.y < D.H - 20 and np.distance_to(D.VILLAGE) > (0.0 if fleeing else 150.0) \
					and (not walls.active() or walls.crossing_cls(n.pos, np, "wild") == null): # (a wall turns a deer back too)
					n.pos = np
				else:
					n.vel = -n.vel

	if _cache_parts_on: _mark("nodes: regrow, deer")
	_night_watch()
	_burials(dt)
	_herd(dt)
	if _cache_parts_on: _mark("night watch, burials, herds")
	_resettle(dt)
	walls.repairs(dt)
	merge_settlements(dt)
	_tiers(dt)
	_burn_fuel(dt)
	if _cache_parts_on: _mark("settling, walls, tiers, fuel")
	_finds_tick(dt)
	if _cache_parts_on: _mark("finds")
	hunt.update(dt)
	if _cache_parts_on: _mark("hunt")
	_cache_tick_n += 1
	var lod := int(RULES["lod"]["every"]) if lod_on else 1
	var calm_lod := int(RULES["lod"].get("calm_every", lod)) if lod_on else 1
	var calm_jobs: Array = RULES["lod"].get("calm_jobs", [])
	var ph := _warmth_phase()
	if _cache_parts_on: _mark("warmth phase")
	var at: PackedByteArray = ph["warm"]
	var at_pos: PackedVector2Array = ph["pos"]
	var at_rev: int = ph["rev"]
	var i := -1
	for u in units:
		i += 1
		var w := -1 # (the phase's answer, while it still holds: same person, same place, same fires)
		if i < at.size() and u.pos == at_pos[i] and _cache_structs_n == at_rev and units[i] == u: w = at[i]
		var pt := Time.get_ticks_usec() if _cache_parts_on else 0
		var pj: String = ("people: " + str(u.job.get("type", "(no task)")) if not u.dead else "people: (dead)") if _cache_parts_on else ""
		if lod > 1 and not hot(u): # (level of detail: out of danger, every lod-th tick with lod times the step; eating and pastimes coarser still)
			var n: int = calm_lod if str(u.job.get("type", "")) in calm_jobs else lod
			if (u.id + _cache_tick_n) % n == 0:
				u._cache_dt = dt * n
				update_unit(u, dt * n, w)
			elif _cache_parts_on: pj = "people: (not due, LOD)"
		else:
			u._cache_dt = dt
			update_unit(u, dt, w)
		if _cache_parts_on: part(pj, Time.get_ticks_usec() - pt)
	if _cache_parts_on: _mark("PEOPLE (all, the loop)")
	fog_t -= dt
	if fog_t <= 0:
		fog_t = 0.2
		fog_update()
	if _cache_parts_on: _mark("fog")
	for p in predators: update_predator(p, dt)
	battle.update(dt) # (after everyone has moved and struck: battle.gd, docs/battle.md §3.9)
	predators = predators.filter(func(p): return not p.fled and not p.dead)
	_update_guardian(dt)
	if _cache_parts_on: _mark("predators, guardian")
	contracts.update(dt)
	evo.update(dt)
	if _cache_parts_on: _mark("contracts, evolution")
	hz.update(dt)
	nat.update(dt)
	if _cache_parts_on: _mark("hazards, nature")
	react.update(dt)
	folk.update(dt)
	challenges.update(dt)
	life.update(dt)
	gossip.update(dt)
	if _cache_parts_on: _mark("reactions, folk, challenges, life, gossip")
	careers.update(dt)
	if _cache_parts_on: _mark("careers")
	rivals.update(dt)
	war.update(dt)
	if _cache_parts_on: _mark("rivals")
	legacy.update(dt)
	wear_t -= dt
	if wear_t <= 0:
		wear_t = 1.0
		for k in worn_cells():
			if wear[k] > 0.0: wear[k] *= 0.996
	if _cache_parts_on: _mark("legacy, wear")
	_update_vice(dt)
	if _cache_parts_on: _mark("Steward (_update_vice)")
	improve.update(dt)
	if _cache_parts_on: _mark("improve")
	if storyteller: ranks.update(dt)
	policy.update(dt)
	crisis.update(dt)
	director.update(dt)
	if _cache_parts_on: _mark("ranks, policy, crisis, director")
	roads.update(dt)
	if _cache_parts_on: _mark("roads")
	_update_births(dt)

	for p in popups:
		p["t"] += dt
		p["pos"].y -= dt * (14.0 if p["big"] else 22.0)
	popups = popups.filter(func(p): return p["t"] < p["life"])
	if flood_fx > 0: flood_fx = maxf(0, flood_fx - dt * 0.08)
	check_events()
	if _cache_parts_on: _mark("births, popups, events")

## Turn the storyteller layer on or off (vision_plan.md §2, 0.5; rules.json storyteller): with
## it off the game is the society alone, its rules and the player's policies: no emergency
## mode, no director (pacing, mercy gifts), no challenges, no rank rites or gates, no
## victory paths (defeat still ends a chronicle), no scenario script, and the contract
## kinds it owns are not offered. A New Game setting (`storyteller`) and a game master's verb.
func set_storyteller(on: bool) -> void:
	storyteller = on
	if not on and crisis.active(): crisis.end()
	crisis.on = on
	director.on = on
	challenges.on = on
	ranks.gates = on
	if not on: challenges.offered = ""

## Every name already given in this game (the living and the dead).
## A name for someone new to the tribe (a newborn, a newcomer): the culture's names first,
## then names built from parts.
func new_name() -> String:
	var free: Array = D.BIRTH_NAMES.filter(func(n): return unit_by_name(n) == null)
	return free.pick_random() if not free.is_empty() else Names.pick(_names_taken())

func _names_taken() -> Dictionary:
	var out := {}
	for u in units: out[u.name] = true
	return out

## Births a second now (rules.json births): one per `every` s for each `per_lines` grown
## family lines, tapering as the beds fill past beds.crowd_at, slower in winter and in
## gloom. 0 when there is no bed or food for a child.
func birth_rate() -> float:
	var cb: Dictionary = RULES["births"]
	var alive := living()
	var cap := pop_cap()
	if alive.size() >= cap or stock["food"] < story.count(cb["min_food"]): return 0.0
	var secure: float = soc.food_security() # (model §10: births follow food security, smoothly)
	if secure <= 0.0: return 0.0
	var grown := alive.filter(func(u): return u.role != "child").size()
	var r: float = maxf(1.0, float(grown) / float(cb["per_lines"])) / float(cb["every"]) * secure
	r *= crowd_taper(float(alive.size()) / maxf(1.0, cap))
	if hz.winter(): r *= float(cb["winter"])
	if folk.mood < float(cb["low_mood"]): r *= float(cb["low_mood_mult"])
	return r

## Past rules.json beds.crowd_at of the beds taken, how much of the usual birth rate is
## left (1 below it, 0 at full, falling as (room left / room at crowd_at)^crowd_k).
func crowd_taper(fill: float) -> float:
	var at := float(RULES["beds"]["crowd_at"])
	if fill <= at: return 1.0
	return pow(clampf((1.0 - fill) / maxf(0.01, 1.0 - at), 0.0, 1.0), float(RULES["beds"]["crowd_k"]))

func _update_births(dt: float) -> void:
	var cb: Dictionary = RULES["births"]
	var rate := birth_rate()
	if rate > 0.0:
		birth_timer += dt * rate * float(cb["every"]) # (in seconds of the base pace: a story's "births" adds those)
		if birth_timer > float(cb["every"]):
			birth_timer = 0
			stock["food"] -= float(cb["cost"])
			note_food("out", "births", float(cb["cost"]))
			var nm := new_name()
			var parents: Array = living().filter(func(o): return o.role == "" and residents_of(settlement_of(o.home)).size() < beds_at(settlement_of(o.home))) # (born where there is a bed)
			if parents.is_empty(): parents = living().filter(func(o): return o.role == "" and o.home.distance_to(D.VILLAGE) < 60)
			var u: E.Unit = folk.make_child(nm, fam.pick_parent(parents)) # (born into the parent's family: families with room at home first)
			remember(u, tr("was born beside the tribal bonfire on Day %d") % day(), 5)
			folk.lift(float(cb["mood"]))
			units.append(u)
			evo.on_birth(u)
			var bf: E.Family = fam.by_id(u.family_id) if u.parent_id >= 0 else null # (the house they are born into)
			if bf != null: add_log(tr("%s (%s) was born into the house of %s.") % [tr(nm), tr(D.TRAITS[u.traits[0]]["name"]), tr(bf.name)], "story", [u])
			else: add_log(tr("%s (%s) was born into the tribe.") % [tr(nm), tr(D.TRAITS[u.traits[0]]["name"])], "story", [u])
			popup(u.pos + Vector2(0, -24), tr("%s is born!") % tr(nm), Color("#ffd6f0"), true)
			react.trigger("birth", {"at": u.pos})
	else:
		birth_timer = maxf(0, birth_timer - dt)

# ------------------------------------------------------------------ Tier 3: Vice-Chieftains
## Vice-Chieftain slots: one, and a second with Tribal Code or the Council of Elders (never
## more than there are offices).
func vice_slots() -> int: return mini(vice.size(), 1 + roundi(inv.add("offices")) + (1 if evo.has_trad("council_of_elders") else 0)) # (the Tribal Code: one more, config/techs.json)

## Why u can't take this Vice-Chieftain role right now ("" = they can). Any free slot
## works for either role; a person moving between roles frees their old slot.
func appoint_block(u: E.Unit, role: String) -> String:
	if u == null or u.dead or u.gone or u.role == "leaving" or not vice.has(role): return "unavailable"
	if u.role == "child": return "child"
	if vice[role] == u.id: return "already"
	if role == "warchief" and not ranks.may(u, "war_chief"): return "rank"
	var used := 0
	for k in vice:
		if vice[k] >= 0 and k != role and vice[k] != u.id: used += 1
	if used >= vice_slots(): return "no_slot"
	return ""

func appoint(u: E.Unit, role: String) -> bool:
	if appoint_block(u, role) != "": return false
	vacate(u)
	var old := unit_by_id(vice[role]) # (the one replaced steps down)
	if old: vacate(old)
	vice[role] = u.id
	offices_lost.erase(role)
	u.title = "Steward" if role == "steward" else "War Chief"
	remember(u, tr("was appointed %s of the tribe on Day %d") % [tr(u.title), day()], 7)
	evo.drift("ranked", 8.0)
	add_log(tr("%s appointed as Vice-Chieftain (%s).") % [tr(u.name), tr(u.title)], "vice", [u])
	return true

## The Steward's need rule (rules.json vice.steward needs): for each resource the tribe can
## gather now, how far its stock is below its target, 0..1. Targets are counts that grow
## with the tribe, or a share of the stores (food: the granaries full). Only what can be gathered
## near home counts (the tools for stone, a known find for herbs and ore). A game master
## reads it too.
var _cache_needs := {}
var _cache_needs_t := -1.0
func steward_needs() -> Dictionary:
	if _cache_needs_t == time and _cache_in_tick: return _cache_needs # (asked by every trade's holder: once a tick)
	var out := {}
	var tg := steward_needs_targets()
	for res in tg: out[res] = clampf(1.0 - float(stock.get(res, 0.0)) / maxf(1.0, float(tg[res])), 0.0, 1.0)
	_cache_needs = out
	_cache_needs_t = time
	return out

## The Steward's target for each resource the tribe can gather now (rules.json vice.steward
## needs: a count, or food's share of what the stores hold); only what can be gathered near
## home counts. Read by steward_needs() and the society model's allocation (society.gd).
## Once a tick inside the tick: a town's placements asked for it for every idle hand, and
## each ask walked the nodes for every resource (find_node).
var _cache_targets := {}
var _cache_targets_t := -1.0
func steward_needs_targets() -> Dictionary:
	if _cache_targets_t == time and _cache_in_tick: return _cache_targets
	var sw: Dictionary = RULES["vice"]["steward"]
	var out := {}
	for res in sw["needs"]:
		var nd: Dictionary = sw["needs"][res]
		if not story.holds(nd.get("when", {})): continue
		var t := food_cap() * float(nd["of_store"]) if nd.has("of_store") else float(story.count(nd["target"])) # (food: the granaries full)
		if res != "lore" and res != "food" and find_node(res, D.VILLAGE, D.region_at(D.VILLAGE), float(sw["area_r"])) == null: continue # (nothing of it to gather near home)
		out[res] = t
	_cache_targets = out
	_cache_targets_t = time
	return out

## Send u to the work `choice` (a resource to gather, "food" (a field with a free place first),
## "build" at `unbuilt`, "lore" for the rites, "art"): the Steward's verb, and anyone's who
## chooses their own work by the one rule (society.gd). Gathering is weighed (weigh.gd): with
## nothing of it within a safe walk, the other of food and wood, a site, or nothing (false).
func set_to_work(u: E.Unit, choice: String, unbuilt = null, fallback := true) -> bool:
	if not _cache_parts_on: return _set_to_work_raw(u, choice, unbuilt, fallback)
	var t0 := Time.get_ticks_usec()
	var r = _set_to_work_raw(u, choice, unbuilt, fallback)
	part("  of all: set_to_work (decide)", Time.get_ticks_usec() - t0)
	return r

func _set_to_work_raw(u: E.Unit, choice: String, unbuilt = null, fallback := true) -> bool:
	if soc.GOODS.has(choice): return soc.assign_craft(u, choice) # (a good made indoors, at home)
	if choice == "heal": return soc.assign_heal(u)
	if choice == "order": return soc.assign_keep_order(u)
	if choice == "train": return soc.assign_train(u)
	if choice == "cook": return soc.assign_cook(u)
	if choice == "explore": # (scouting the land in reach not yet seen: society.gd explored_coverage)
		if explore_target(u) == null: return false
		assign_explore(u)
		give_shift(u)
		return true
	var sw: Dictionary = RULES["vice"]["steward"]
	var at := home_spot(u) # (work is sought round their own house: the walk home at night is short)
	var crop := choice
	var field := free_field(at, float(sw["area_r"]), crop_types(crop)) if choice == "food" or not crop_types(choice).is_empty() else null
	if choice != "food" and field == null and not crop_types(choice).is_empty(): return false # (a crop grows only at a field with a free place)
	if field: choice = "field" # (food: a field or dock with a free place before the wild)
	if not choice in ["build", "lore", "art", "field"] and find_node(choice, at, D.region_at(at), float(sw["area_r"]), [], u) == null: # (a field is at home: not weighed)
		if not fallback: # (the one rule: the caller takes the next best by price, society.gd place())
			var some := find_node(choice, at, D.region_at(at), float(sw["area_r"]))
			if some != null:
				var why := weigh.why_not(weigh.plan(u, choice), some.pos)
				weigh.note_refused(u, why if why != "" else "cold")
			return false
		choice = _steward_instead(u, choice, unbuilt, float(sw["area_r"])) # (the old rule's fallback: weighed, nothing of it within a safe walk)
		if choice == "": return false
	if choice == "build" and unbuilt == null: return false
	match choice:
		"field": assign_field(u, field, "", crop)
		"build": assign_build(u, unbuilt)
		"lore": assign_ritual(u, u.home + Vector2(randf_range(-60, 60), -randf_range(30, 70)))
		"art": folk.start_art(u)
		_:
			var opts := {"bank": D.region_at(at), "area": at, "area_r": float(sw["area_r"])}
			if choice == "food": # (to the wild food that yields this season, as the society model credits it)
				var ks: Array = soc.yielding_kinds(hz.season_idx())
				var n := find_node("food", at, D.region_at(at), float(sw["area_r"]), ks, u) if not ks.is_empty() else null
				if n: opts["node_id"] = n.id
			assign_gather(u, choice, opts)
	if choice != "build" and choice != "art": give_shift(u) # (gathering, fields, rites: a stint, then a new look at what is needed)
	return true

## What the Steward gives `u` instead of gathering `res` when no place for it is a safe walk
## away (weigh.gd): the other of food and wood if it is, a building site, else "" (nothing).
func _steward_instead(u: E.Unit, res: String, unbuilt, reach: float) -> String:
	var at := home_spot(u)
	for other in ["food", "wood"]:
		if other != res and find_node(other, at, D.region_at(at), reach, [], u) != null: return other
	if unbuilt: return "build"
	var some := find_node(res, at, D.region_at(at), reach)
	if some != null:
		var why := weigh.why_not(weigh.plan(u, res), some.pos)
		weigh.note_refused(u, why if why != "" else "cold")
	return ""

## Relieve the holder of a Vice-Chieftain role, freeing the slot. Returns false if nobody holds it.
func dismiss(role: String) -> bool:
	var u := unit_by_id(vice.get(role, -1))
	if not vice.has(role) or vice[role] < 0: return false
	vice[role] = -1
	if u == null: return true
	vacate(u)
	add_log(tr("%s steps down as Vice-Chieftain.") % tr(u.name), "vice", [u])
	return true

## `u` holds no office any more (dismissed, replaced, dead or gone): the one place an office
## and its title are cleared together.
func vacate(u: E.Unit) -> void:
	for k in vice:
		if vice[k] == u.id:
			vice[k] = -1
			if u.dead or u.gone or u.role == "leaving": offices_lost[k] = {"id": u.id, "day": day()} # (lost, not dismissed: a succession)
	u.title = ""

## The office lost to a death or a departure and still empty ("" = none): the succession
## dilemma's state, the condition `vacant`.
func lost_office() -> String:
	for k in vice:
		if vice[k] < 0 and offices_lost.has(k): return k
	return ""

## Fill a lost office by the state's succession (story action `appoint`): u takes the seat, or
## with u null the Council leaves it empty and the loss is put to rest. False if u may not take it.
func succeed(role: String, u: E.Unit) -> bool:
	if not vice.has(role): return false
	if u == null:
		offices_lost.erase(role)
		return true
	return appoint(u, role)

## Who would succeed to a lost office: the late holder's kin who may take it (`heir`) and the
## ablest grown-up who may (`able`: the best at lore for the Steward, the hardest hitter for
## the War Chief). Either may be null.
func successors(role: String) -> Dictionary:
	var late := unit_by_id(int(offices_lost.get(role, {}).get("id", -1)))
	var pool: Array = living().filter(func(u): return u.role == "" and appoint_block(u, role) == "")
	var heir: E.Unit = null
	if late:
		for u in pool:
			if u.parent_id == late.id or (late.parent_id >= 0 and (u.id == late.parent_id or u.parent_id == late.parent_id)):
				heir = u
				break
	var able: E.Unit = null
	if role == "warchief":
		var hh := hardest_hitters(pool, 1)
		able = hh[0] if not hh.is_empty() else null
	else:
		for u in pool:
			if able == null or u.lv("lore") > able.lv("lore"): able = u
	return {"late": late, "heir": heir, "able": able}

## Free for other work: no job, or only an idle act of everyday life (life.gd).
func is_idle(u: E.Unit) -> bool: return u.job.is_empty() or u.job.get("type", "") == "life" or u.job.get("leisure", false) # (a pastime, a carving or rites taken up idly, is free time)

## How readily a grown-up can be called away for a chore: 0 idle (no work, or an idle act),
## 1 gathering or working a field (work that keeps), -1 not to be called (other work, asleep, a crew, a child).
func spare_hand(u: E.Unit) -> int:
	if u.dead or u.role != "" or u.sleeping: return -1
	if is_idle(u): return 0
	return 1 if u.job.get("type", "") in ["gather", "field"] else -1

## The spare hand nearest `at` (within `reach`), the idle before gatherers; the War Chief stays.
func _nearest_spare(at: Vector2, reach: float) -> E.Unit:
	var best: E.Unit = null
	var best_k := 0
	for u in units:
		var k := spare_hand(u)
		if k < 0 or u.title == "War Chief" or u.pos.distance_to(at) > reach: continue
		if best == null or k < best_k or (k == best_k and u.pos.distance_to(at) < best.pos.distance_to(at)):
			best = u
			best_k = k
	return best

## Every job type update_unit() runs (a job of any other type would silently do nothing).
const JOB_TYPES := ["move", "gather", "bury", "tend", "field", "cover", "aid", "warm", "shelter", "firefight", "look", "startle",
	"life", "meal", "depart", "art", "craft", "heal", "keep_order", "train", "cook", "trade_trip", "build", "seek", "attack", "envoy", "experiment", "explore", "ritual"]

## What must always hold in a running game; returns the broken rules ([] when all is well).
## Tests call it after ticking; a game master can call it to sanity-check the world.
func check_invariants() -> Array:
	var bad: Array = []
	for k in stock:
		if not k in D.RESOURCES: bad.append("stock holds an unknown resource '%s'" % str(k))
		elif is_nan(float(stock[k])) or float(stock[k]) < -0.01: bad.append("stock %s is %s" % [k, str(stock[k])])
	for r in D.RESOURCES:
		if not stock.has(r): bad.append("stock lacks %s" % r)
	if hz.winter_kind != "" and not hz.winters()["kinds"].has(hz.winter_kind): bad.append("unknown winter kind '%s'" % hz.winter_kind)
	if oxen < 0: bad.append("oxen %d" % oxen)
	var ids := {}
	for u in units:
		if ids.has(u.id): bad.append("two units share id %d" % u.id)
		ids[u.id] = true
		if u.dead and u.title != "": bad.append("%s is dead but still titled %s" % [u.name, u.title])
		if u.dead: continue
		for j in [u.job, u.resume_job]:
			if not j.is_empty() and not j.get("type", "") in JOB_TYPES: bad.append("%s has a job of unknown type %s" % [u.name, str(j.get("type"))])
		if u.hp > u.max_hp + 0.01 or is_nan(u.hp): bad.append("%s has hp %.1f of %.1f" % [u.name, u.hp, u.max_hp])
		if u.morale < -0.01 or u.morale > 100.01: bad.append("%s has morale %.1f" % [u.name, u.morale])
		if u.fatigue < -0.01 or u.fatigue > 100.01: bad.append("%s has fatigue %.1f" % [u.name, u.fatigue])
		if u.career != "" and (careers.def(u.career).is_empty() or u.role == "child"): bad.append("%s has career %s" % [u.name, u.career])
		if u.spouse_id >= 0:
			var sp = unit_by_id(u.spouse_id)
			if sp == null or sp == u: bad.append("%s is married to a missing person %d" % [u.name, u.spouse_id])
			elif not sp.dead and sp.spouse_id != u.id: bad.append("%s is married to %s, who is married to %d" % [u.name, sp.name, sp.spouse_id])
		if u.role == "contract" and contracts.by_id(u.contract_id) == null: bad.append("%s is on missing contract %d" % [u.name, u.contract_id])
		for j in [u.job, u.resume_job]:
			var dc = contracts.by_id(int(j.get("dropoff", -1)))
			if dc and not contracts.is_running(dc): bad.append("%s still hauls to the %s contract %d" % [u.name, dc.status, dc.id])
		var role := "steward" if u.title == "Steward" else ("warchief" if u.title == "War Chief" else "")
		if u.title != "" and (role == "" or vice[role] != u.id): bad.append("%s is titled %s but holds no such office" % [u.name, u.title])
	for p in predators:
		if p.dead: bad.append("a slain %s is still kept" % p.kind)
	for role in vice:
		if vice[role] < 0: continue
		var h := unit_by_id(vice[role])
		if h == null or h.dead: bad.append("the %s office is held by a missing or dead person" % role)
		elif h.title != ("Steward" if role == "steward" else "War Chief"): bad.append("%s holds %s but is titled '%s'" % [h.name, role, h.title])
	return bad

func _update_vice(dt: float) -> void:
	vice_timer -= dt
	if vice_timer > 0: return
	var vc: Dictionary = RULES["vice"]
	vice_timer = float(vc["every"])
	var steward := unit_by_id(vice["steward"])
	if steward and not steward.dead and not rest_time(): # no work handed out at night (in a deadly cold, weigh keeps errands within reach of a fire)
		var sw: Dictionary = vc["steward"]
		var rest_below := float(sw.get("rest_below", 0.0))
		var needs := steward_needs()
		var starving: bool = float(needs.get("food", 0.0)) >= float(sw["starving"]) # (rest cures no hunger)
		var idle := living().filter(func(u): return is_idle(u) and u.role == "" and u.id != steward.id and u.pos.distance_to(u.home) < float(vc["steward_reach"]) \
			and u.sick <= 0.0 and (u.hp >= u.max_hp * rest_below or starving) and soc.steward_places(u)) # (the sick and the badly hurt are left to rest, unless the tribe is starving; the Steward places a share civic of the idle, the rest choose for themselves: households, society.md §15.3)
		for u in idle: # (the one rule: each to the work their hand is worth most at, the next best if it can't be done; nothing worth a hand = rest)
			if soc.place(u, site_for(u)):
				gain_xp(steward, "lore", float(sw["xp"]))
				evo.practice(steward, "lead", float(sw["practice"]))
		if not idle.is_empty():
			add_log(tr("Steward %s put %d idle hands to work (%s).") % [tr(steward.name), idle.size(), tr(steward_policy)], "vice", [steward])
	danger.cull() # (a man-eater is hunted down when the lives at stake outweigh the hands' time, War Chief or none: danger.gd)
	var chief := unit_by_id(vice["warchief"])
	if chief and not chief.dead: # (how many the threat needs and who is best for it: threat.gd)
		var sent: Array = threat.dispatch(D.VILLAGE, float(vc["warchief_range"]), float(vc["reach"]), float(vc["min_hp"]), int(vc["fighters"]))
		if not sent.is_empty(): add_log(tr("War Chief %s rallies warriors against the beast!") % tr(chief.name), "vice", [chief])

# ------------------------------------------------------------------ village building (Tier 1)
## Why `type` can't be laid out at p ("" if it can). A wall here is a ring round p (`size`
## its radius); a wall of any shape is a line: walls.line_block().
func can_place(type: String, p: Vector2, size := 0.0) -> String:
	var sd: Dictionary = D.STRUCTURES[type]
	var radius := size if size > 0.0 else float(sd["r"])
	if p.x < radius or p.y < radius or p.x > D.W - radius or p.y > D.H - radius: return "Off the map"
	var cost := place_cost(type, TAU * size if sd.get("wall", false) and size > 0.0 else 0.0)
	if struct_block(type) != "": return struct_block(type)
	if stock["wood"] < cost["wood"]: return "Not enough wood"
	if stock["stone"] < cost["stone"]: return "Not enough stone"
	if sd.get("bridge", false): return bridges.block(bridges.snap(p)) # (across a river, not beside it)
	if D.river_dist(p) < D.RIVER_HALF + 15: return "Too close to the river"
	if not sd.get("wall", false) and type != "roadworks": # footprints may not overlap, nor stand on a wall's line
		var r: float = float(sd["r"])
		for o in structures:
			if o.type == "roadworks": continue
			if o.a != o.b:
				if walls.dist(o, p) < r + float(walls.C["thick"]): return "On a wall's line"
				continue
			if o.pos.distance_to(p) < r + struct_r(o) - 4.0: return "Too close to another building"
	return ""

## Whether the stores hold `cost` ({resource: amount}).
func can_afford(cost: Dictionary) -> bool:
	for r in cost:
		var n = cost[r]
		if not r in D.RESOURCES or not (n is int or n is float) or is_nan(float(n)) or n < 0: return false # (an unknown resource, or a price that is no number, can't be paid)
		if float(stock[r]) < float(n): return false
	return true

## Pay `cost` from the stores, all or nothing: false (and nothing taken) if it can't be paid.
## Every price the tribe pays goes through here, so check-then-pay can't drift apart.
func spend(cost: Dictionary) -> bool:
	if not can_afford(cost): return false
	for r in cost: stock[r] = float(stock.get(r, 0.0)) - float(cost[r])
	if cost.has("food"): note_food("out", "spent", float(cost["food"])) # (feasts, gifts, prices)
	return true

## Add `amounts` ({resource: n}, negative takes, never below 0) to the stores. Input from
## outside comes through here: unknown resource ids and non-numbers are ignored, never stored.
## Returns what was actually given.
func give(amounts: Dictionary) -> Dictionary:
	var out := {}
	for r in amounts:
		var n = amounts[r]
		if not r in D.RESOURCES or not (n is float or n is int) or is_nan(float(n)) or is_inf(float(n)):
			push_warning("give: ignored %s: %s" % [str(r), str(n)])
			continue
		var before := float(stock[r])
		stock[r] = maxf(0.0, before + float(n))
		out[r] = stock[r] - before
		if r == "food": note_food("in" if out[r] > 0.0 else "out", "given", absf(out[r])) # (story actions, contracts, the hunt's meat)
	return out

## Lay out a building site (`size`: a wall's radius, 0 = the default one).
func place_structure(type: String, p: Vector2, size := 0.0) -> E.Structure:
	if D.STRUCTURES.get(type, {}).get("bridge", false): p = bridges.snap(p) # (a bridge stands across the river nearest the spot)
	if can_place(type, p, size) != "": return null
	var cost := place_cost(type, TAU * size if D.STRUCTURES[type].get("wall", false) and size > 0.0 else size)
	if not spend({"wood": cost["wood"], "stone": cost["stone"]}): return null
	if D.STRUCTURES[type].get("wall", false): # (a wall round a point: a ring of pieces, `size` its radius; walls.place_line for any shape)
		var made: Array = walls.ring(type, p, size if size > 0.0 else float(D.STRUCTURES[type]["r"]), "village", false, true, 2)
		walls.record_payment(made, cost)
		for w in made: rivals.on_structure_placed(w)
		add_log(tr("Construction site laid out: %s.") % tr(D.STRUCTURES[type]["name"]), "build")
		return made[0] if not made.is_empty() else null
	var s := add_structure(type, p, false, "village", true)
	rivals.on_structure_placed(s)
	add_log(tr("Construction site laid out: %s.") % tr(D.STRUCTURES[type]["name"]), "build")
	return s

## Spend lore to finish an idea now. Practice already done makes it cheaper; the tribe's
## best shaman teaches everyone in the village.
func research(tech_id: String) -> String:
	var t: Dictionary = evo.tech_def(tech_id)
	if t.is_empty(): return "Unknown tech"
	if has_tech(tech_id): return "Already known"
	if not evo.prereqs_met(tech_id): return "Requires prior wisdom"
	var cost: int = evo.lore_cost(tech_id)
	if not spend({"lore": cost}): return "Not enough lore"
	evo.breakthrough(tech_id, best_unit("lore", false), "taught")
	return ""

## Bring every outdated home and wall up to the current era's style.
func outdated() -> Array:
	return structures.filter(func(s): return s.built and not s.reno and ours(s) and s.type in D.STYLED and s.style < evo.era) # (settlements too)

var BLD: Dictionary = RULES["buildings"] # one building at a time: renovate, upgrade, demolish

func reno_cost(list: Array) -> Dictionary:
	var w := 0
	var st := 0
	for s in list:
		w += ceili(place_cost(s.type, s.size)["wood"] * float(BLD["renovate_wood"]))
		if evo.era >= 3: st += int(BLD["stone_era3"])
	return {"wood": w, "stone": st}

## Work it takes to finish a renovation or an upgrade.
func reno_need(s: E.Structure) -> float:
	if s.upgrade != "": return float(D.STRUCTURES[s.upgrade]["work"]) * float(BLD["upgrade_work"])
	return s.work * float(BLD["renovate_work"])

## What a building can be made into: [{to, wood, stone, why}] ("why" = "" when it can be done now).
func upgrades_for(s: E.Structure) -> Array:
	var out: Array = []
	for o in BLD["upgrades"].get(s.type, []):
		var to: String = o.get("to", "")
		if not D.STRUCTURES.has(to): continue
		var a: Dictionary = D.STRUCTURES[s.type]
		var b: Dictionary = D.STRUCTURES[to]
		var k := float(BLD.get("upgrade_cost", 1.0)) * (s.size / float(walls.C["cost_len"]) if s.a != s.b else 1.0) # (a wall piece costs by its length)
		var w := maxi(int(BLD.get("min_wood", 0)), ceili((b["wood"] - a["wood"]) * k))
		var st := maxi(0, ceili((b.get("stone", 0) - a.get("stone", 0)) * k))
		var why := ""
		if struct_block(to) != "": why = struct_block(to)
		elif not s.built or s.reno: why = tr("Busy")
		elif ranks.block("fine_craft") != "": why = ranks.block("fine_craft")
		elif stock["wood"] < w or stock["stone"] < st: why = tr("Needs %d wood and %d stone") % [w, st] if st > 0 else tr("Needs %d wood") % w
		out.append({"to": to, "wood": w, "stone": st, "why": why})
	return out

## Rebuild one building into structure type `to` (an upgrade path in config). Returns "" or why not.
func upgrade(id: int, to: String, helpers: Array = []) -> String:
	var s := struct_by_id(id)
	if s == null or not ours(s): return tr("No such building")
	for o in upgrades_for(s):
		if o["to"] != to: continue
		if o["why"] != "": return o["why"]
		if not spend({"wood": o["wood"], "stone": o["stone"]}): return tr("Not enough wood")
		s.reno = true
		s.reno_progress = 0.0
		s.upgrade = to
		_send_renovators([s], helpers)
		add_log(tr("Work begins to make the %s into a %s.") % [tr(D.STRUCTURES[s.type]["name"]), tr(D.STRUCTURES[to]["name"])], "build")
		return ""
	return tr("It can't become that")

## Rebuild one old building in the current era's style. Returns "" or why not.
func renovate_one(id: int, helpers: Array = []) -> String:
	var s := struct_by_id(id)
	if s == null or not s in outdated(): return tr("Nothing to renovate")
	if ranks.block("fine_craft") != "": return ranks.block("fine_craft")
	var cost := reno_cost([s])
	if not spend(cost):
		return tr("Needs %d wood and %d stone") % [cost["wood"], cost["stone"]] if cost["stone"] > 0 else tr("Needs %d wood") % cost["wood"]
	s.reno = true
	s.reno_progress = 0.0
	_send_renovators([s], helpers)
	return ""

## Why a building can't be pulled down ("" = it can).
func demolish_block(s: E.Structure) -> String:
	if s == null or not ours(s): return tr("No such building")
	if s.type in BLD["demolish"].get("never", []): return tr("The tribe will not pull this down")
	return ""

## Pull a building down (a building site is cancelled): part of its wood and stone back.
func demolish(id: int) -> String:
	structs_changed() # (the buildings change: built_of() and near_warmth() look again)
	var s := struct_by_id(id)
	var why := demolish_block(s)
	if why != "": return why
	var sd: Dictionary = D.STRUCTURES[s.type]
	var k := float(BLD["demolish"].get("refund", 0.5)) if s.built else (1.0 if s.paid and s.progress <= 0.0 else float(BLD["demolish"].get("refund", 0.5)))
	if s.paid:
		var pc: Dictionary = s.paid_cost if not s.paid_cost.is_empty() else place_cost(s.type, s.size)
		stock["wood"] += floorf(pc.get("wood", 0) * k)
		stock["stone"] += floorf(pc.get("stone", 0) * k)
	for u in units:
		if u.bed_id == s.id:
			u.bed_id = -1
			u.bed_pos = null
		if u.home_id == s.id: u.home_id = -1
		if u.job.get("struct_id", -1) == s.id: set_job(u, {})
	if s.type == "aurochs_pen": oxen = mini(oxen, OX_PER_PEN * maxi(0, structures.filter(func(o): return o != s and o.built and ours(o) and o.type == "aurochs_pen").size()))
	structures.erase(s)
	add_log(tr("The %s is pulled down.") % tr(sd["name"]), "build")
	return ""

func renovate(helpers: Array) -> String:
	var list := outdated()
	if list.is_empty(): return tr("Nothing to renovate")
	var cost := reno_cost(list)
	if not spend(cost):
		return tr("Needs %d wood and %d stone") % [cost["wood"], cost["stone"]] if cost["stone"] > 0 else tr("Needs %d wood") % cost["wood"]
	for s in list:
		s.reno = true
		s.reno_progress = 0.0
	_send_renovators(list, helpers)
	add_log(tr("The tribe rebuilds %d homes and walls in the style of the %s.") % [list.size(), tr(D.ERA_NAMES[evo.era])], "build")
	return ""

## Send people to rebuild `list`: the chieftain's picks, else each settlement's own free hands.
func _send_renovators(list: Array, helpers: Array) -> void:
	if not helpers.is_empty(): # (the people the chieftain picked)
		var i := 0
		for u in helpers:
			assign_build(u, list[i % list.size()])
			i += 1
	else: # each settlement's own free hands rebuild its homes
		var taken := {}
		for p in settlements():
			var here: Array = list.filter(func(s): return settlement_of(s.pos) == p)
			if here.is_empty(): continue
			var free: Array = living().filter(func(u): return u.role == "" and not taken.has(u.id) and (is_idle(u) or u.job.get("type", "") == "ritual") and D.region_at(u.home) == D.region_at(p))
			free.sort_custom(func(a, b): return a.home.distance_to(p) < b.home.distance_to(p))
			var crew: Array = free.filter(func(u): return u.home.distance_to(p) < 450).slice(0, 3)
			if crew.is_empty(): crew = free.slice(0, 1)
			var i := 0
			for u in crew:
				taken[u.id] = true
				assign_build(u, here[i % here.size()])
				i += 1

func finish_reno(s: E.Structure, u: E.Unit) -> void:
	s.reno = false
	s.style = evo.era
	if s.upgrade != "": # it becomes the new building, with everything that brings
		s.type = s.upgrade
		s.upgrade = ""
		s.work = D.STRUCTURES[s.type]["work"]
		complete_structure(s, u)
	else: popup(s.pos + Vector2(0, -30), tr("Renovated"), Color("#b6f28a"))
	gain_xp(u, "craft", 4)
	var next: E.Structure = null # the nearest old home still waiting in this settlement
	for o in structures:
		if o.reno and ours(o) and not _reno_taken(o) and settlement_of(o.pos) == settlement_of(s.pos) and (next == null or o.pos.distance_to(u.pos) < next.pos.distance_to(u.pos)): next = o
	if next == null:
		for o in structures:
			if o.reno and ours(o) and settlement_of(o.pos) == settlement_of(s.pos): next = o
	if next: assign_build(u, next)

## The settlement (from settlements()) a point belongs to: the nearest one, water or not
## (what a building or a home counts toward). For where a person can set out from, use home_of().
func settlement_of(p: Vector2) -> Vector2:
	var best: Vector2 = D.VILLAGE
	for q in settlements():
		if q.distance_to(p) < best.distance_to(p): best = q
	return best

func _reno_taken(s: E.Structure) -> bool:
	return living().any(func(w): return w.job.get("type", "") == "build" and w.job.get("struct_id", -1) == s.id)

# ------------------------------------------------------------------ milestone events
## The first of rules.json state_dilemmas whose conditions on the state hold and whose time
## has come (every_days since it last came, or never with once), "" for none.
func _state_dilemma() -> String:
	for e in RULES.get("state_dilemmas", {}).get("list", []):
		var id := str(e.get("id", ""))
		if not DILEMMAS.has(id): continue
		var k := "state:" + id
		if flags.has(k) and (bool(e.get("once", false)) or day() < int(flags[k]) + int(e.get("every_days", 10))): continue
		if story.holds(e.get("when", {})): return id
	return ""

func check_events() -> void:
	if pending_event != "": return
	if legacy.pending != "": # endings come first
		_fire_event(legacy.pending)
		return
	if not dilemma_gap_ok(): # a breath between dilemmas: only the urgent come now, the rest wait in their queues
		_fire_urgent()
		return
	if not story.pending.is_empty(): # the scenario's scripted events
		_fire_event(story.pending.pop_front())
	elif not cult.pending.is_empty(): # the culture's dilemmas
		_fire_event(cult.pending.pop_front())
	elif not flags.has("overpop") and story.holds(RULES["triggers"]["overpop"]):
		flags["overpop"] = true
		_fire_event("overpop")
	elif evo.pending_era > 1 and not flags.has("era%d" % evo.pending_era):
		flags["era%d" % evo.pending_era] = true
		_fire_event("era%d" % evo.pending_era)
		evo.pending_era = 0
	elif _state_dilemma() != "": # (a conflict in the society: rules.json state_dilemmas)
		var sd := _state_dilemma()
		flags["state:" + sd] = day()
		_fire_event(sd)
	elif not flags.has("chosen") and story.holds(RULES["triggers"]["chosen"]):
		flags["chosen"] = true
		_fire_event("chosen")
	elif folk.pending != "":
		folk.pending = ""
		_fire_event("festival")
	elif nat.pending != "":
		var ne: String = nat.pending
		nat.pending = ""
		_fire_event(ne)
	elif not rivals.pending.is_empty():
		_fire_event(rivals.pending.pop_front())
	elif opening and not flags.has("first_day") and story.holds(RULES["triggers"]["first_day"]):
		flags["first_day"] = true
		_first_day()
	elif not flags.has("last_stand") and story.holds(RULES["triggers"]["last_stand"]): # few are left: the ending is a choice
		flags["last_stand"] = true
		_fire_event("last_stand")
	elif challenges.offered != "" and not challenges.posed: # the council proposes a challenge
		challenges.posed = true
		_fire_event("challenge")
	elif hz.pending != "": # the autumn decision
		var he: String = hz.pending
		hz.pending = ""
		_fire_event(he)
	elif soc.pending != "": # the households grumble at the spread of the purses
		var se: String = soc.pending
		soc.pending = ""
		_fire_event(se)
	elif life.pending != "": # a family in despair wants to leave
		var le: String = life.pending
		life.pending = ""
		_fire_event(le)
	elif fam.pending != "": # a house divides, or its heir is unclear
		var fe: String = fam.pending
		fam.pending = ""
		_fire_event(fe)

var steward_routine := true # the Steward decides routine matters (dilemmas with "routine"); a player setting

## Whether a dilemma may be put to the chieftain now: day one (the opening teaches the
## rhythm), or rules.json dilemmas min_gap_hours game hours since the last one paused the game.
func dilemma_gap_ok() -> bool:
	return day() <= 1 or time - last_posed_t >= float(RULES["dilemmas"]["min_gap_hours"]) * D.DAY_LEN / 24.0

## A dilemma that may not wait for the gap: marked "urgent" in dilemmas.json, or listed in
## rules.json dilemmas.urgent (waiting would change its options: the flood, the last stand...).
func is_urgent(id: String) -> bool:
	return bool(DILEMMAS.get(id, {}).get("urgent", false)) or id in RULES["dilemmas"]["urgent"]

## Within the gap: fire the first urgent dilemma waiting in a queue, if any (the others stay queued).
func _fire_urgent() -> void:
	for q in [story.pending, cult.pending, rivals.pending]:
		for i in q.size():
			if is_urgent(str(q[i])):
				var id: String = q[i]
				q.remove_at(i)
				_fire_event(id)
				return
	if not flags.has("last_stand") and is_urgent("last_stand") and story.holds(RULES["triggers"]["last_stand"]):
		flags["last_stand"] = true
		_fire_event("last_stand")
		return
	for src in [nat, hz, life]:
		if src.pending != "" and is_urgent(src.pending):
			var e: String = src.pending
			src.pending = ""
			_fire_event(e)
			return

func _fire_event(id: String) -> void:
	cult.on_event(id)
	if _decide_routine(id): return
	last_posed_t = time
	pending_event = id
	if not auto.on: paused = true # (the automated mode answers it at the next tick: autopilot.gd)
	event_fired.emit(id)

## A routine dilemma (config "routine": {"prefer": [option indexes]}) is the Steward's to
## decide when one is appointed: the first preferred option that can be chosen, reported in
## the chronicle and as a notice instead of asked. Returns true if it was decided.
func _decide_routine(id: String) -> bool:
	if not steward_routine or not DILEMMAS.has(id) or not DILEMMAS[id].has("routine"): return false
	var st := unit_by_id(vice["steward"])
	if st == null or st.dead: return false
	var view: Dictionary = event_def(id)
	for idx in DILEMMAS[id]["routine"].get("prefer", []):
		var i := int(idx)
		if i < 0 or i >= view.get("options", []).size() or not view["options"][i].get("enabled", true): continue
		var label: String = view["options"][i]["label"]
		pending_event = id
		resolve_event(id, i)
		add_log(tr("Steward %s decided the routine matter of %s: %s.") % [tr(st.name), view.get("title", id), label], "vice", [st])
		alert(tr("Steward %s decided: %s") % [tr(st.name), label], D.VILLAGE, "info", [st])
		return true
	return false

func flood_strike() -> void:
	cult.on_event("great_flood")
	flood_fx = 1.0
	var gf: Dictionary = nat.C["great_flood"]
	var lost := floori(stock["food"] * float(gf["food_lost"]))
	stock["food"] -= lost
	note_food("out", "flood", lost)
	var hurt := 0
	for u in living():
		if D.river_dist(u.pos) < float(gf["hit_radius"]):
			hurt_unit(u, u.max_hp * float(gf["hit_damage"]), null)
			hurt += 1
			remember(u, tr("survived the Great Flood on Day %d") % day(), 7)
	for s in our_built():
		if hit_by(s, "flood") and D.river_dist(s.pos) < float(gf["building_radius"]):
			s.built = false
			buildings_changed()
			s.progress = s.work * float(gf["rebuild"])
	add_log(tr("The Great Flood strikes! %d food washed away, %d hurt, riverside structures damaged.") % [lost, hurt], "danger")
	flags["flood_active"] = time

func best_unit(skill: String, exclude_contract := true) -> E.Unit:
	var best: E.Unit = null
	for u in living():
		if exclude_contract and u.role == "contract": continue
		if best == null or u.lv(skill) > best.lv(skill): best = u
	return best

## The `n` hardest hitters of `pool`, hardest first (story's "fighters:<n>"). Each one's attack is
## read once: it used to be read twice for every comparison of the sort, and a reading walks
## the tribe's arms, trades and weapon racks (a dilemma cost a town seconds). The same sort on
## the same attack values picks the same people in the same order.
func hardest_hitters(pool: Array, n: int) -> Array:
	var atk := {} # id -> attack
	for u in pool: atk[u.id] = unit_atk(u)
	var out: Array = pool.duplicate()
	out.sort_custom(func(a, b): return atk[a.id] > atk[b.id])
	return out.slice(0, n)

## Civilization-style dilemmas. Each option: {label, desc, enabled}.
func event_def(id: String) -> Dictionary:
	if rivals.owns_event(id): return rivals.event_def(id)
	if legacy.owns_event(id): return legacy.event_def(id)
	if nat.owns_event(id): return nat.event_def(id)
	if folk.owns_event(id): return folk.event_def(id)
	if challenges.owns_event(id): return challenges.event_def(id)
	if life.owns_event(id): return life.event_def(id)
	if fam.owns_event(id): return fam.event_def(id)
	if cult.owns_event(id): return cult.event_def(id)
	if story.owns_event(id): return story.event_def(id)
	if DILEMMAS.has(id): return story.dilemma_view(DILEMMAS[id], _dilemma_vars(id))
	return {}

## The chieftain's dilemmas from config/dilemmas.json (flood, overpop, chosen, era2, era3;
## folk and rivals read theirs too).
var DILEMMAS: Dictionary = preload("res://scripts/config.gd").load_cfg("dilemmas")

## The named values a built-in dilemma's texts use.
func _dilemma_vars(id: String) -> Dictionary:
	var v := {}
	if id == "autumn": v.merge(hz.autumn_vars())
	if id in ["dispute", "strike", "land_dispute", "founding"]: v.merge(soc.dispute_vars())
	if id == "strike":
		v["keep"] = roundi(soc.keep_now() * 100.0)
		v["civic"] = roundi(soc.civic_now() * 100.0)
	if id == "last_stand":
		var refuge: String = legacy.refuge()
		v["clan"] = refuge
		v["clan_name"] = tr(rivals.clans[refuge]["name"]) if refuge != "" else tr("no clan")
		v["can_merge"] = refuge != ""
		var foe: String = legacy.conqueror()
		v["foe"] = foe
		v["foe_name"] = tr(rivals.clans[foe]["name"]) if foe != "" else tr("no clan")
		v["can_yield"] = foe != ""
	if id == "first_day":
		var sick := unit_by_id(int(flags.get("first_day_sick", -1)))
		var herb: String = rumoured.keys()[0] if not rumoured.is_empty() else ""
		var elder := unit_by_id(int(rumoured.get(herb, -1)))
		v["sick"] = tr(sick.name) if sick else tr("Someone")
		v["sick_who"] = "id:%d" % sick.id if sick else ""
		v["herb"] = tr(D.FINDS[herb]["name"]) if herb != "" else tr("healing plants")
		v["elder"] = tr(elder.name) if elder else tr("The elders")
	if id == "succession": # (the office lost and who could take it: sim.successors())
		var role := lost_office()
		var sc := successors(role) if role != "" else {}
		v["role"] = role
		v["office"] = tr("Steward" if role == "steward" else "War Chief")
		v["late"] = tr(sc["late"].name) if sc.get("late") else tr("The last holder")
		v["has_heir"] = sc.get("heir") != null
		v["heir"] = tr(sc["heir"].name) if sc.get("heir") else tr("none")
		v["heir_who"] = "id:%d" % sc["heir"].id if sc.get("heir") else ""
		v["has_able"] = sc.get("able") != null
		v["able"] = tr(sc["able"].name) if sc.get("able") else tr("none")
		v["able_who"] = "id:%d" % sc["able"].id if sc.get("able") else ""
	if id == "schism": # (the faithful who would follow a prophet out: grown-ups of a spiritual temper, the best at lore first)
		var faithful: Array = living().filter(func(u): return u.role == "" and arch(u) == str(DILEMMAS[id].get("temper", "mystic")))
		faithful.sort_custom(func(a, b): return a.lv("lore") > b.lv("lore") or (a.lv("lore") == b.lv("lore") and a.id < b.id))
		faithful = faithful.slice(0, int(DILEMMAS[id].get("followers", 4)))
		v["prophet"] = tr(faithful[0].name) if not faithful.is_empty() else tr("A seer")
		v["n"] = faithful.size()
		v["has_followers"] = not faithful.is_empty()
		v["followers"] = "ids:" + ",".join(faithful.map(func(u): return str(u.id)))
	if id in ["era2", "era3"]:
		v["era"] = tr(D.ERA_NAMES[evo.era])
		var lacks: Dictionary = DILEMMAS[id].get("lacks", {}) # (the binding constraint: the need most short, in the dilemma's words)
		var sf: Dictionary = soc.shortfalls()
		var worst := ""
		for need in lacks:
			if worst == "" or float(sf.get(need, 0.0)) > float(sf.get(worst, 0.0)): worst = need
		v["lack"] = tr(lacks[worst]) if worst != "" and float(sf.get(worst, 0.0)) > 0.0 else tr(str(DILEMMAS[id].get("lack_none", "nothing it cannot bear")))
		var voices: Array = []
		var seen := {}
		for u in living():
			var a := arch(u)
			if seen.has(a) or not DILEMMAS[id]["voices"].has(a): continue
			seen[a] = true
			voices.append("%s: %s" % [tr(u.name), tr(DILEMMAS[id]["voices"][a])])
			if voices.size() >= 3: break
		v["voices"] = "  ".join(voices)
	return v

## Slaughter n oxen of the herd (n <= 0: all of them) for their meat (rules.json herds
## "meat" each): the "slaughter" action. Returns how many.
func slaughter(n: int) -> int:
	var k := oxen if n <= 0 else mini(n, oxen)
	if k <= 0: return 0
	oxen -= k
	give({"food": k * float(RULES["herds"].get("meat", 30))})
	add_log(tr("%d oxen are slaughtered; the meat is hung to dry.") % k, "build")
	return k

## A Chosen One of bloodline i (D.CHOSEN) is born: the "chosen" action.
func birth_chosen(i: int) -> Dictionary:
	var def: Dictionary = D.CHOSEN[clampi(i, 0, D.CHOSEN.size() - 1)].duplicate(true)
	def["hero"] = true
	cult.on_chosen(def)
	var u := make_unit(def, D.VILLAGE + Vector2(0, 40))
	remember(u, tr("was born under a lightning sky, bearing a mythic bloodline"), 10)
	units.append(u)
	evo.on_birth(u)
	popup(u.pos + Vector2(0, -30), tr("%s is born!") % tr(def["name"]), Color("#ffd36b"), true)
	return {"chosen_name": tr(def["name"]), "chosen_epithet": tr(def["epithet"])}

## Returns {"text": outcome, "open_contract": bool}
func resolve_event(id: String, idx: int) -> Dictionary:
	pending_event = ""
	if rivals.owns_event(id):
		var txt: String = rivals.resolve(id, idx)
		var ow: String = flags.get("open_war", "")
		flags.erase("open_war")
		return {"text": txt, "open_contract": false, "open_war": ow}
	if nat.owns_event(id): return {"text": nat.resolve(id, idx), "open_contract": false}
	if folk.owns_event(id):
		var ft: String = folk.resolve(id, idx)
		cult.festival() # a tale saved for feasts
		return {"text": ft, "open_contract": false}
	if challenges.owns_event(id):
		var ch: String = challenges.resolve(id, idx)
		add_log(ch, "story")
		return {"text": ch, "open_contract": false}
	if life.owns_event(id):
		var lt: String = life.resolve(id, idx)
		add_log(lt, "story")
		return {"text": lt, "open_contract": false}
	if fam.owns_event(id):
		var ft2: String = fam.resolve(id, idx)
		add_log(ft2, "story")
		return {"text": ft2, "open_contract": false}
	if cult.owns_event(id):
		var ct: String = cult.resolve(id, idx)
		add_log(ct, "story")
		return {"text": ct, "open_contract": false}
	if story.owns_event(id):
		var st: String = story.resolve(id, idx)
		add_log(st, "story")
		return {"text": st, "open_contract": false}
	if legacy.owns_event(id):
		var lr: Dictionary = legacy.resolve(id, idx)
		return {"text": lr["text"], "open_contract": false, "restart": lr["restart"]}
	var out := {"text": "", "open_contract": false}
	if DILEMMAS.has(id):
		var r: Dictionary = story.dilemma_choose(DILEMMAS[id], idx, _dilemma_vars(id))
		out["text"] = r["text"]
		out["open_contract"] = r["vars"].get("open", "") == "contract"
		out["open_seek"] = r["vars"].get("open", "") == "seek"
	add_log(out["text"], "story")
	return out

# ------------------------------------------------------------------ exploration / fog of war
func _fog_init() -> void:
	fog_w = ceili(D.W / D.FOG_CELL)
	fog_h = ceili(D.H / D.FOG_CELL)
	explored.resize(fog_w * fog_h)
	explored.fill(0)
	_cache_cell_region = PackedInt32Array()
	_cache_sight = {} # (the map may be another)
	_cache_sight_sources.clear()
	_cache_building_cells.clear()
	visible.resize(fog_w * fog_h)
	visible.fill(0)
	land_cells = 0
	for j in fog_h:
		for i in fog_w:
			if not D.is_water(_cell_center(i, j)): land_cells += 1
	explored_cells = 0

func _cell_center(i: int, j: int) -> Vector2:
	return Vector2((i + 0.5) * D.FOG_CELL, (j + 0.5) * D.FOG_CELL)

func _cell_idx(p: Vector2) -> int:
	var i := clampi(int(p.x / D.FOG_CELL), 0, fog_w - 1)
	var j := clampi(int(p.y / D.FOG_CELL), 0, fog_h - 1)
	return j * fog_w + i

func is_explored(p: Vector2) -> bool:
	return not fog_enabled or fog_w == 0 or explored[_cell_idx(p)] == 1

func is_visible(p: Vector2) -> bool:
	return not fog_enabled or fog_w == 0 or visible[_cell_idx(p)] == 1

func explored_pct() -> float:
	return 100.0 * explored_cells / maxf(1, land_cells)

func sight(u: E.Unit) -> float:
	return (D.SIGHT_UNIT + 12.0 * u.lv("forage") + (D.SIGHT_SCOUT_BONUS if u.job.get("type", "") == "explore" else 0.0) + (40.0 if evo.has_trad("wayfinders") else 0.0) + inv.add("sight")) * hz.sight_mult() * nat.sight_mult()

## Marks the fog cells within r of p seen now, and explored.
func reveal(p: Vector2, r: float) -> void:
	var fc := D.FOG_CELL
	var i0 := clampi(int((p.x - r) / fc), 0, fog_w - 1)
	var i1 := clampi(int((p.x + r) / fc), 0, fog_w - 1)
	var j0 := clampi(int((p.y - r) / fc), 0, fog_h - 1)
	var j1 := clampi(int((p.y + r) / fc), 0, fog_h - 1)
	var r2 := r * r
	for j in range(j0, j1 + 1):
		var cy := (j + 0.5) * fc
		for i in range(i0, i1 + 1):
			var c := Vector2((i + 0.5) * fc, cy)
			if c.distance_squared_to(p) > r2: continue
			var k := j * fog_w + i
			visible[k] = 1
			if explored[k] == 0:
				explored[k] = 1
				if not D.is_water(c): explored_cells += 1

## The same for what stands still (our buildings, seen every fog_update()): its cells are
## worked out once and kept.
func reveal_fixed(p: Vector2, r: float) -> void:
	_see(_fixed_cells(Vector3(p.x, p.y, r)))

func _fixed_cells(key: Vector3) -> PackedInt32Array:
	if not _cache_sight.has(key):
		if _cache_sight.size() > 4096: _cache_sight.clear()
		_cache_sight[key] = _sight_cells(Vector2(key.x, key.y), key.z)
	return _cache_sight[key]

## Buildings in a town see much of the same ground. Visit their combined
## footprint once, rebuilding it only when a source moves or its sight changes.
func _reveal_buildings() -> void:
	var sources := PackedVector3Array()
	for s in our_built():
		sources.append(Vector3(s.pos.x, s.pos.y, float(D.STRUCTURES[s.type].get("sight", D.SIGHT_STRUCT))))
	if sources != _cache_sight_sources:
		var unique := {}
		for source in sources:
			for cell in _fixed_cells(source): unique[cell] = true
		_cache_building_cells = PackedInt32Array(unique.keys())
		_cache_sight_sources = sources
	_see(_cache_building_cells)

## The fog cells within r of p, each as cell * 2 + 1 if it is land (+ 0 if water).
func _sight_cells(p: Vector2, r: float) -> PackedInt32Array:
	var out := PackedInt32Array()
	if fog_w == 0: return out
	var fc := D.FOG_CELL
	var i0 := clampi(int((p.x - r) / fc), 0, fog_w - 1)
	var i1 := clampi(int((p.x + r) / fc), 0, fog_w - 1)
	var j0 := clampi(int((p.y - r) / fc), 0, fog_h - 1)
	var j1 := clampi(int((p.y + r) / fc), 0, fog_h - 1)
	var r2 := r * r
	for j in range(j0, j1 + 1):
		var cy := (j + 0.5) * fc
		for i in range(i0, i1 + 1):
			var c := Vector2((i + 0.5) * fc, cy)
			if c.distance_squared_to(p) > r2: continue
			out.append((j * fog_w + i) * 2 + (0 if D.is_water(c) else 1))
	return out

func _see(cells: PackedInt32Array) -> void:
	for kk in cells:
		var k := kk >> 1
		visible[k] = 1
		if explored[k] == 0:
			explored[k] = 1
			if kk & 1: explored_cells += 1

func fog_update() -> void:
	if fog_w == 0: return
	visible.fill(0)
	var seen := {} # (a town's people stand in a few fog cells: one look per cell and sight, not one per person)
	for u in units:
		if u.dead: continue
		var sr := sight(u)
		var key := _cell_idx(u.pos) * 4096 + int(sr)
		if seen.has(key): continue
		seen[key] = true
		reveal(u.pos, sr)
	_reveal_buildings()
	_lookouts()
	if guardian and not guardian.dead: reveal(guardian.pos, 260)
	for lm in landmarks:
		if not lm["found"] and visible[_cell_idx(lm["pos"])] == 1: _discover(lm)

## Why the tribe can't have a building type yet ("" = it can): the tech it needs
## (structures.json "tech") or the age ("era"). Translated.
func struct_block(type: String) -> String:
	var sd: Dictionary = D.STRUCTURES.get(type, {})
	if sd.is_empty(): return tr("No such building")
	if sd.has("tech") and not has_tech(sd["tech"]): return tr("Requires %s") % tr(evo.tech_def(sd["tech"])["name"])
	if sd.has("invention") and not inv.has(str(sd["invention"])): return tr("Requires %s") % tr(inv.def(str(sd["invention"])).get("name", ""))
	if evo.era < int(sd.get("era", 1)): return tr("Requires the %s") % tr(D.ERA_NAMES.get(int(sd["era"]), ""))
	if sd.has("gate"): return ranks.block(str(sd["gate"])) # (a rank the tribe must hold: a Master Builder for the great works)
	return ""

## How much more lore a ritual at `p` gives: the highest "ritual_mult" of our buildings
## within 140 (shrine, temple, altar), else 1.
func ritual_mult(p: Vector2) -> float:
	var m := 1.0
	for s in structs_near(p, 140.0): # (the grid: what stands round the place, not every building)
		m = maxf(m, float(D.STRUCTURES[s.type].get("ritual_mult", 1.0)))
	return m

## Longhouses (structures.json "hearth_bond"): those asleep under one roof grow closer.
func _hearths(dt: float) -> void:
	hearth_t -= dt
	if hearth_t > 0.0: return
	hearth_t = 2.0
	var roofs: Array = [] # the longhouses that stand
	for s in our_built():
		if float(D.STRUCTURES[s.type].get("hearth_bond", 0.0)) > 0.0: roofs.append(s)
	if roofs.is_empty(): return
	var sleepers_of := {} # hut id -> those asleep in it (the living in the order of `units`, as a scan gave them)
	for u in living():
		if u.sleeping and u.bed_id >= 0:
			if not sleepers_of.has(u.bed_id): sleepers_of[u.bed_id] = []
			sleepers_of[u.bed_id].append(u)
	for s in roofs: # (the same huts, in the same order: the bonds are made as they were)
		var hb := float(D.STRUCTURES[s.type].get("hearth_bond", 0.0))
		var sleepers: Array = sleepers_of.get(s.id, [])
		for i in sleepers.size():
			for j in range(i + 1, sleepers.size()):
				life.add_bond(sleepers[i], sleepers[j], hb * 2.0) # (both ways at once: hb a second, every 2 s)

## Lookout towers (structures.json "lookout") call out what comes into their sight: a war
## band on the march (once per clan per band) or a wolf pack (once per pack), before anyone else
## sees it. They mark the beasts and warriors spotted (p.spotted).
func _lookouts() -> void:
	for s in our_built():
		if not D.STRUCTURES[s.type].get("lookout", false): continue
		var sd: Dictionary = D.STRUCTURES[s.type]
		var r := float(sd.get("sight", D.SIGHT_STRUCT))
		for p in predators:
			if p.spotted or p.dead or p.fled or p.pos.distance_to(s.pos) > r: continue
			var raid: bool = p.kind == "warrior" and p.raid
			if not raid and p.kind != "wolf": continue
			for o in predators: # the whole band or pack at once
				if not o.dead and o.kind == p.kind and o.clan == p.clan and o.pos.distance_to(p.pos) < 200.0: o.spotted = true
			var t: String = tr(sd["spots"]["raid"]) % tr(rivals.clans[p.clan]["name"]) if raid else tr(sd["spots"]["wolves"])
			alert(t, p.pos, "danger")

func _discover(lm: Dictionary) -> void:
	lm["found"] = true
	contracts.on_landmark(lm)
	var finder: E.Unit = null
	for u in living():
		if finder == null or u.pos.distance_to(lm["pos"]) < finder.pos.distance_to(lm["pos"]): finder = u
	inv.feat("landmark", tr("Discovered %s") % tr(lm["name"]), finder,
		{"desc": (tr("%s %s.") % [tr(finder.name), tr(lm["text"])]) if finder else "", "at": lm["pos"]})
	var rw: Dictionary = lm.get("reward", {})
	var parts: Array = []
	var got := give(rw)
	for k in got: parts.append(tr("+%d %s") % [got[k], tr(k)])
	if lm.has("devotion"):
		add_devotion(lm["devotion"])
		parts.append(tr("+%d devotion") % lm["devotion"])
	if lm.has("reveal"): reveal(lm["pos"], lm["reveal"])
	for tid in lm.get("insight", {}):
		if not has_tech(tid):
			evo.seed(tid, lm["insight"][tid], finder)
			parts.append(tr("inspires %s") % tr(evo.tech_def(tid)["name"]))
	var who: String = tr(finder.name) if finder else tr("The tribe")
	add_log(tr("Discovery! %s %s (%s).") % [who, tr(lm["text"]), ", ".join(parts)], "story" if lm["kind"] != "den" else "danger", [finder])
	popup(lm["pos"] + Vector2(0, -40), tr("Discovered: %s") % tr(lm["name"]), Color("#ffd36b"), true)
	if finder:
		remember(finder, tr("%s on Day %d") % [tr(lm["text"]), day()], 6)
		gain_xp(finder, "forage", 15)

## The nearest point on the map edge (where beasts leave), `out` beyond it (or inside if < 0).
func way_out(p: Vector2, out := -10.0) -> Vector2:
	var best := Vector2(-out, p.y)
	var d := p.x
	if D.W - p.x < d:
		d = D.W - p.x
		best = Vector2(D.W + out, p.y)
	if p.y < d:
		d = p.y
		best = Vector2(p.x, -out)
	if D.H - p.y < d:
		best = Vector2(p.x, D.H + out)
	return best

## Nearest unexplored land cell, preferring the scout's own side of the water (crossing costs a detour)
## and steering clear of known saber-tooth dens. In a deadly cold, only cells the scout can
## come back from (weigh.gd), unless `weighed` is false.
var _cache_cell_region := PackedInt32Array() # fog cell -> its region, -1 for river (explore_target)
func explore_target(u: E.Unit, weighed := true) -> Variant:
	var wctx := weigh.plan(u, "", "explore") if weighed else {}
	var best: Variant = null
	var best_score := INF
	var my_side := D.region_at(u.pos)
	var cross := {} # region -> extra walk to get there over a ford
	for f in D.FORDS:
		for e in [["a", "ra", "b", "rb"], ["b", "rb", "a", "ra"]]:
			if f[e[1]] != my_side: continue
			var extra: float = u.pos.distance_to(f[e[0]]) + 300.0
			if extra < cross.get(f[e[3]], INF): cross[f[e[3]]] = extra
	var dens: Array = landmarks.filter(func(l): return l["found"] and l["kind"] == "den").map(func(l): return l["pos"])
	if _cache_cell_region.size() != fog_w * fog_h: # (what a fog cell is never changes: river or land, and its region)
		_cache_cell_region.resize(fog_w * fog_h)
		for j in fog_h:
			for i in fog_w:
				var cc := _cell_center(i, j)
				_cache_cell_region[j * fog_w + i] = -1 if D.in_river(cc) else D.region_at(cc)
	for j in fog_h:
		for i in fog_w:
			var k := j * fog_w + i
			if explored[k] == 1 or _cache_cell_region[k] < 0: continue
			var c := _cell_center(i, j)
			var score: float = c.distance_to(u.pos)
			if score >= best_score: continue
			var side := _cache_cell_region[k]
			if side != my_side: score += cross.get(side, 4000.0)
			for dp in dens:
				if c.distance_to(dp) < 450: score += 2500.0
			if score < best_score:
				if not weigh.fits(wctx, c): continue
				best_score = score
				best = c
	return best
