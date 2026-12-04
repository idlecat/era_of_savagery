## The fully automated mode (config/autopilot.json, docs/simulation.md §17.5). Owned by the
## simulation as `sim.auto`. While `on`, nothing waits for a person: it sits in the chieftain's
## seat and answers every question the game puts by its policy (the format of the metrics
## game-master policies, tests/policies/*.json), deterministically, inside the tick.
##
## - The questions that would pause the game don't: a dilemma (sim._fire_event), a contract's
##   emergency (contracts.interrupt), an envoy at a clan's fire (rivals.envoy_arrived) leave
##   the game running, and step() answers them at the start of the next tick.
## - Once a game day (update()): an empty office is filled, the policy's rules run, and a
##   contract is sealed every few days.
## - An ending: a victory goes on; a defeat is left to the HUD, which starts a new chronicle.
##
## The functions a game-master runner shares (tools/metrics.gd): pick(), run_rules(), seal_one().
extends RefCounted

const D = preload("res://scripts/data.gd")
const E = preload("res://scripts/entities.gd")

var C: Dictionary = preload("res://scripts/config.gd").load_cfg("autopilot")

## Set before a new chronicle begins (hud.gd, after a defeat in the automated mode): the next
## game starts with the mode on (main.gd).
static var carry_on := false

var sim
var on := false # the mode (set_on(); saved with the game)
var rule_t := {} # policy rule index -> sim time it last ran
var last_seal := -1e9 # sim time a contract was last sealed (or tried)
var day_seen := -1 # the last game day update() ran its daily round
var was_improve := true # improve.on before the mode turned it on (given back when it turns off)
var tally := {"decided": 0, "emergencies": 0, "sealed": 0, "parleys": 0} # for a game master and the HUD

func _init(s) -> void:
	sim = s

## Turn the mode on or off (the HUD's toggle, a game master, --auto). Turning it on lets the
## Steward lay out improvements (the player's switch is given back when it turns off) and
## answers whatever is waiting at the next tick.
func set_on(b: bool) -> void:
	if b == on: return
	on = b
	if on:
		was_improve = sim.improve.on
		sim.improve.on = true
		day_seen = -1 # (fill the offices at once)
	else:
		sim.improve.on = was_improve
	sim.add_log(sim.tr(str(C["texts"]["on" if on else "off"])), "vice")

func policy() -> Dictionary: return C["policy"]

## Called at the start of every tick (sim._tick): answer what is waiting, then the daily round.
func step() -> void:
	if not on: return
	_answer()
	if sim.day() != day_seen:
		day_seen = sim.day()
		daily()

## What is waiting: the dilemma, interrupted contracts, the Steward's choice of improvement.
func _answer() -> void:
	var id: String = sim.pending_event
	if id != "" and not sim.legacy.owns_event(id):
		var view: Dictionary = sim.event_def(id)
		var opts: Array = view.get("options", [])
		if opts.is_empty():
			sim.pending_event = ""
		else:
			var i := decide(id, opts)
			var label := str(opts[i].get("label", ""))
			sim.resolve_event(id, i)
			tally["decided"] += 1
			sim.add_log(sim.tr(str(C["texts"]["decided"])) % [str(view.get("title", id)), label], "vice")
	elif id != "" and sim.legacy.owns_event(id) and sim.legacy.path_of(id) not in ["defeat", "merged"]:
		sim.resolve_event(id, 0) # (a victory: the chronicle goes on)
	for c in sim.contracts.list.duplicate():
		if c.status != "interrupted": continue
		var eff: Array = sim.contracts.allowed_effects(c)
		var e: String = eff[0] if str(policy().get("emergency", "first")) == "first" else eff[-1]
		sim.contracts.resolve(c, e)
		tally["emergencies"] += 1
		sim.add_log(sim.tr(str(C["texts"]["emergency"])) % [sim.contracts.title(c.plan), sim.contracts.effect_text(e)], "vice")
	if not sim.improve.asking.is_empty(): sim.improve.choose(sim.improve.asking["options"][0], "")
	if sim.paused and sim.pending_event == "": sim.paused = false # (what paused the game before the mode turned on is answered)

## The option the mode takes for dilemma `id` (its `opts` as event_def() gave them, or read
## here): its routine answer if it has one that can be chosen (what a Steward would do), else
## pick_from() by the policy. The dilemma is read once: a view may roll the game's dice.
func decide(id: String, opts: Array = []) -> int:
	if opts.is_empty(): opts = sim.event_def(id).get("options", [])
	for idx in sim.DILEMMAS.get(id, {}).get("routine", {}).get("prefer", []):
		var i := int(idx)
		if i >= 0 and i < opts.size() and opts[i].get("enabled", true): return i
	return pick_from(opts, str(policy().get("dilemmas", "first")))

## The first (or `how` "last") option of dilemma `id` that can be chosen (0 if none can).
func pick(id: String, how := "first") -> int: return pick_from(sim.event_def(id).get("options", []), how)

## The first (or `how` "last") of the options `opts` that can be chosen (0 if none can).
func pick_from(opts: Array, how := "first") -> int:
	var ok: Array = []
	for i in opts.size():
		if opts[i].get("enabled", true): ok.append(i)
	if ok.is_empty(): return 0
	return ok[-1] if how == "last" else ok[0]

## Once a game day: fill an empty office, run the policy's rules, seal a contract when due.
func daily() -> void:
	var pol := policy()
	if pol.get("steward", true) and sim.unit_by_id(sim.vice["steward"]) == null: _appoint("steward", "lore")
	if pol.get("warchief", false) and sim.unit_by_id(sim.vice.get("warchief", -1)) == null: _appoint("warchief", "combat")
	run_rules(pol, rule_t)
	var cp: Dictionary = pol.get("contracts", {})
	if not cp.is_empty() and sim.time - last_seal >= float(cp.get("every_days", 3)) * D.DAY_LEN and not sim.contracts.list.any(func(c): return sim.contracts.is_running(c)):
		last_seal = sim.time
		if seal_one(cp): tally["sealed"] += 1

## The office `role` goes to the grown-up best at `skill` who may take it (by id on a tie).
func _appoint(role: String, skill: String) -> void:
	var best: E.Unit = null
	for u in sim.living():
		if u.role != "" or u.title != "" or sim.appoint_block(u, role) != "": continue
		if best == null or u.lv(skill) > best.lv(skill): best = u
	if best != null: sim.appoint(best, role)

## A policy's rules: each {when, do, order, set, every_days, once} whose conditions hold runs at
## most every `every_days` days (`rule_t` remembers when each last ran).
func run_rules(pol: Dictionary, times: Dictionary) -> void:
	var rules: Array = pol.get("rules", [])
	for i in rules.size():
		var ru: Dictionary = rules[i]
		var last: float = times.get(i, -1e9)
		if ru.get("once", false) and times.has(i): continue
		if sim.time - last < float(ru.get("every_days", 1)) * D.DAY_LEN - 1.0: continue
		if not sim.story.holds(ru.get("when", {})): continue
		times[i] = sim.time
		if ru.has("do"): sim.story.run(ru["do"], null, {})
		if ru.has("order"): sim.improve.order(str(ru["order"]))
		for pid in ru.get("set", {}): sim.policy.set_choice(pid, str(ru["set"][pid]), "policy")

## Seal a contract of the first kind in `cp.kinds` that can be, led by the free person best at
## it, with the offline persona's plan (contracts.seal()). False if none could be.
func seal_one(cp: Dictionary) -> bool:
	var skill := {"settle": "craft", "research": "lore", "seek": "forage", "war": "combat"}
	for kind in cp.get("kinds", ["settle"]):
		if not skill.has(kind) or not sim.contracts.kind_allowed(kind): continue
		if kind == "research" and sim.evo.candidates().is_empty(): continue
		var terms := {}
		if kind == "war":
			var met: Array = sim.rivals.clans.keys().filter(func(id): return sim.rivals.clans[id]["met"])
			if met.is_empty(): continue
			terms = {"kind": "war", "target": met[0], "objective": "loot"}
		var best = null
		for u in sim.contracts.available_helpers():
			if kind == "war" and not sim.ranks.may(u, "lead_war"): continue
			if best == null or u.lv(skill[kind]) > best.lv(skill[kind]): best = u
		if best == null: continue
		var res: Dictionary = sim.contracts.seal(best, kind, str(cp.get("directive", "")), terms)
		if res["ok"]: return true
	return false

## An envoy at a clan's fire (rivals.envoy_arrived, the mode on): it offers config parley.offer,
## the clan's chief answers by its own rules (rivals.chief_reply()), and only an acceptance is
## sealed; then the envoy walks home.
func parley(u: E.Unit, id: String) -> void:
	var R = sim.rivals
	var offer: Dictionary = R.empty_terms()
	offer.merge(C["parley"]["offer"], true)
	offer = R.sanitize_terms(offer, R.empty_terms(), id)
	var r: Dictionary = R.chief_reply(R.parley_ctx(u, id, offer, "", [], 0), u)
	var cname: String = sim.tr(str(R.clans[id]["name"]))
	if str(r.get("verdict", "")) == "accept":
		var what: String = R.seal(u, id, offer, 0)
		sim.add_log(sim.tr(str(C["texts"]["parley_sealed"])) % [sim.tr(u.name), cname, what], "vice", [u])
	else:
		sim.add_log(sim.tr(str(C["texts"]["parley_none"])) % [cname, sim.tr(u.name)], "vice", [u])
	tally["parleys"] += 1
	R.end_parley(u, id)

## For a game master: whether the mode is on, its policy and what it has done.
func summary() -> Dictionary:
	return {"on": on, "policy": policy().duplicate(true), "tally": tally.duplicate()}
