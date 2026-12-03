## Gossip: how news and ideas spread (sim.gossip, config/gossip.json, docs/simulation.md
## §14.9). The tribe has no one mind: each family knows for itself what its members saw and
## what they were told, and news passes from family to family when people meet, along the
## ties between them.
##
## - A piece of news is an id with the families that know it (`news`). Whoever posts it says
##   who knows at once (`post()`: the witnesses' families); `tell()` adds a family.
## - Once every `every` seconds each awake person off work in camp (`camp`: at their home
##   settlement eating, idle or at an idle act) talks with one of the others in camp there, at
##   random; two talking (life.gd conversations, the idle chat) pass news between them alone
##   (`_private()`: the private channel); and each person at work who meets others (the pairs the bonds' pass found this
##   second, life.gd: within its `near`; found here with gossip's own near/max_near when
##   everyday life is off) may hear from them each piece of news their family lacks
##   and the other's has, at `rate(listener, teller)` a second: the setting's rate (a chat
##   between them, a meal side by side, or just being near) times the trust between them
##   (`trust()`: kin and close friends wholly, strangers some, rivals not at all).
## - What the tribe decides together reads common talk: `common(id)`, the families of at
##   least common_at of the grown-ups it concerns know it (`share()`): those whose home is the
##   settlement nearest where it happened (news with a place), or the whole tribe. People of an
##   outpost eat, sleep and work there, so its news reaches home only with someone who passes.
## - News lasts as long as its poster keeps it (`forget()`); a branch family takes what the
##   house it left knew (`inherit()`).
## - Ideas use the same meeting rule: evolution.gd's lore spread scales its chance by
##   `weight()` (the setting and the trust, relative to strangers working side by side).
##
## The first kind of news is remembered danger (danger.gd: each mark is news); fame is the second
## (fame(): a deed or a quarrel, which makes those who hear it think better or worse of whom it
## is about). With `on` false
## every family knows everything at once (the tribe-wide memory of before) and weight() is 1.
## For a game master: summary(), tell(), knows().
extends RefCounted

const D = preload("res://scripts/data.gd")
const E = preload("res://scripts/entities.gd")
const Config = preload("res://scripts/config.gd")

var C: Dictionary = Config.load_cfg("gossip")
var sim
var news: Dictionary = {} # id -> {kind, t, at (Vector2.INF: no place), known: {family id: true}, share}
var serial: int = 0 # for new ids (next_id())
var spread_t: float = 0.0
var spread_log: Array = [] # the last pieces of news that ended their spread: {kind, secs} (secs to common talk; -1 forgotten before)

func _init(s) -> void:
	sim = s

func on() -> bool: return bool(C.get("on", true))

## A fresh id for a piece of news of `kind` ("danger:12").
func next_id(kind: String) -> String:
	serial += 1
	return "%s:%d" % [kind, serial]

## The family a person belongs to (their family id; the founder's own id before families
## are made).
func fam_id(u: E.Unit) -> int:
	if u == null: return -1
	if u.family_id >= 0: return u.family_id
	return sim.fam.of(u).id

## Post news `id` of `kind` that happened `at` (Vector2.INF: nowhere in particular), known at
## once by the families of `who` (people) and `fams` (ids). Posting an id that exists adds
## those families to it.
func post(id: String, kind: String, who: Array = [], fams: Array = [], at := Vector2.INF) -> void:
	if not news.has(id): news[id] = {"kind": kind, "t": sim.time, "at": at, "known": {}, "share": 0.0}
	var k: Dictionary = news[id]["known"]
	for u in who:
		if u is E.Unit: learn(id, fam_id(u))
	for f in fams: learn(id, int(f))
	_measure(id)

## The families of everyone awake within witness_r of `at` who saw it (and `also`).
func witnesses(at: Vector2, also: Array = []) -> Array:
	var out: Array = also.duplicate()
	var r := float(C["witness_r"])
	for o in sim.units_near(at, r):
		if not o.dead and not o.sleeping and not sim.in_hut(o) and o.pos.distance_to(at) < r and not o in out: out.append(o)
	return out

## Tell family `fid` the news `id` (a game master, or a rule).
func tell(id: String, fid: int) -> void:
	if not news.has(id): return
	learn(id, fid)
	_measure(id)

## Family `fid` comes to know news `id` (once): what the news does to those who hear it is done
## here (fame: their regard for whom it is about, fame()).
func learn(id: String, fid: int) -> void:
	var n: Dictionary = news.get(id, {})
	if n.is_empty() or n["known"].has(fid): return
	n["known"][fid] = true
	if n.has("about"): _regard(fid, n["about"], float(n["bond"]))

## The grown members of family fid think better (bond > 0) or worse of each of `about` (ids),
## none of their own family. Hearsay is not a meeting: it moves regard only between the rival
## and the friend lines (life.json bonds), so it makes nobody a friend or a rival by itself
## and deepens no friendship or rivalry (being friends has its weight: grief, help, company).
func _regard(fid: int, about: Array, bond: float) -> void:
	var f = sim.fam.by_id(fid)
	if f == null: return
	var hi := float(sim.life.C["bonds"]["friend_at"]) - 0.5
	var lo := float(sim.life.C["bonds"]["rival_at"]) + 0.5
	for m in sim.fam.living_members(f):
		if m.role == "child": continue
		for d_id in about:
			var d = sim.unit_by_id(int(d_id))
			if d == null or d.dead or d == m or fam_id(d) == fid: continue
			var was: float = sim.life.bond(m, d)
			var now: float = minf(was + bond, maxf(was, hi)) if bond > 0.0 else maxf(was + bond, minf(was, lo))
			if now != was: sim.life.set_bond(m, d, now)

## Whether family `fid` knows news `id` (everyone knows what isn't gossip, and with gossip off).
func knows(fid: int, id: String) -> bool:
	if not on() or id == "" or not news.has(id): return true
	return news[id]["known"].has(fid)

## The share of the grown-ups it concerns whose family knows it (measured once every `every`
## seconds and when posted or told).
func share(id: String) -> float:
	if not on() or not news.has(id): return 1.0
	return float(news[id]["share"])

## Whether it is common talk: known by the families of at least common_at of the grown-ups it
## concerns.
func common(id: String) -> bool:
	return share(id) >= float(C["common_at"]) - 1e-6

func forget(id: String) -> void:
	if news.has(id) and not news[id].has("common_t"): _logged(news[id]["kind"], -1.0)
	news.erase(id)

func _logged(kind: String, secs: float) -> void:
	spread_log.append({"kind": kind, "secs": snappedf(secs, 0.1)})
	if spread_log.size() > int(C["keep_log"]): spread_log.pop_front()

## How fast news (of `kind`, "" any) became common talk, over the last ones that ended their
## spread: how many, how many became common talk, the median seconds it took, and the share
## forgotten before.
func spread_stats(kind := "") -> Dictionary:
	var log_k: Array = spread_log.filter(func(h): return kind == "" or h["kind"] == kind)
	var secs: Array = log_k.filter(func(h): return float(h["secs"]) >= 0.0).map(func(h): return float(h["secs"]))
	secs.sort()
	return {"n": log_k.size(), "common": secs.size(), "median_secs": secs[secs.size() / 2] if not secs.is_empty() else -1.0,
		"never": 0.0 if log_k.is_empty() else float(log_k.size() - secs.size()) / float(log_k.size())}

## A branch family takes with it what the house it left knew.
func inherit(from_fid: int, to_fid: int) -> void:
	for id in news:
		if news[id]["known"].has(from_fid): news[id]["known"][to_fid] = true

## How much a teller is trusted: kin wholly (kin), else the bond between them from rival_at
## (nothing) to close_at (wholly) (life.json bonds).
func trust(a: E.Unit, b: E.Unit) -> float:
	if sim.life.kin(a, b): return float(C["trust"]["kin"])
	var bc: Dictionary = sim.life.C["bonds"]
	var lo := float(bc["rival_at"])
	var hi := float(bc["close_at"])
	return clampf((sim.life.bond(a, b) - lo) / (hi - lo), 0.0, 1.0)

## Where the two are together: "chat" (talking with each other), "meal" (eating side by side),
## "near" (anything else; "camp" is camp talk, update()).
func setting(a: E.Unit, b: E.Unit) -> String:
	if a.talk_with == b.id and b.talk_with == a.id: return "chat"
	var ja: Dictionary = a.job
	var jb: Dictionary = b.job
	if int(ja.get("with", -1)) == b.id or int(jb.get("with", -1)) == a.id: return "chat"
	if ja.get("type", "") == "meal" and jb.get("type", "") == "meal" and a.pos.distance_to(b.pos) < float(C["meal_r"]): return "meal"
	return "near"

## The chance a second that `listener` hears a piece of news from `teller`.
func rate(listener: E.Unit, teller: E.Unit) -> float:
	return float(C["rate"][setting(listener, teller)]) * trust(listener, teller)

# ------------------------------------------------------------ fame: a good name and ill fame
## News of what someone did, that makes those who hear it think better or worse of them: a
## deed of `deeds` (from ranks.deed(); its exact key, else a key ending in "_" that is a prefix
## of it) raises every
## hearer family's bond with the doer by its number; a quarrel lowers it with both by
## `quarrel`. Known at once by the doers' families and those who saw it; forgotten after
## fame.days. With gossip off every family hears it at once.
func fame(about: Array, bond: float, at: Vector2, kind: String) -> void:
	if bond == 0.0 or about.is_empty(): return
	var ids: Array = about.map(func(u): return u.id)
	if not on():
		for f in sim.fam.households(): _regard(f.id, ids, bond)
		return
	var id := next_id(kind)
	news[id] = {"kind": kind, "t": sim.time, "at": at, "known": {}, "share": 0.0, "about": ids, "bond": bond,
		"until": sim.time + float(C["fame"]["days"]) * D.DAY_LEN}
	post(id, kind, witnesses(at, about), [], at)

## A deed was done (ranks.deed): news of it, if it is one that makes a name (fame.deeds).
func deed(u: E.Unit, key: String) -> void:
	var deeds: Dictionary = C["fame"]["deeds"]
	var w := float(deeds.get(key, 0.0))
	if w == 0.0:
		for k in deeds:
			if String(k).ends_with("_") and key.begins_with(k): w = float(deeds[k])
	if w != 0.0 and u != null and not u.dead: fame([u], w, u.pos, "deed")

## Two quarrelled (life.gd): news of it, which cools those who hear it toward both.
func quarrel(a: E.Unit, b: E.Unit) -> void:
	fame([a, b], float(C["fame"]["quarrel"]), a.pos, "quarrel")

## The meeting rule for ideas (evolution.gd's lore): the setting's rate and the trust, relative
## to strangers side by side (rate.near x the trust of a bond of 0). 1 with gossip off.
func weight(listener: E.Unit, teller: E.Unit) -> float:
	if not on(): return 1.0
	var bc: Dictionary = sim.life.C["bonds"]
	var stranger := -float(bc["rival_at"]) / (float(bc["close_at"]) - float(bc["rival_at"]))
	return rate(listener, teller) / (float(C["rate"]["near"]) * stranger)

## News passes between those who meet, once every `every` seconds.
const BITS := 62 # (open news per word of a family's mask in update(); under 63 so a shift never reaches the sign)

func update(dt: float) -> void:
	if not on() or news.is_empty(): return
	spread_t -= dt
	if spread_t > 0.0: return
	var step := float(C["every"])
	spread_t = step
	for id in news.keys(): # (stale news isn't passed on: fame lasts fame.days)
		if float(news[id].get("until", INF)) < sim.time: forget(id)
	var open: Array = [] # the news not yet heard by every family that is here
	for id in news:
		if float(news[id]["share"]) < 1.0 - 1e-6: open.append(id)
	if not open.is_empty():
		_private(open, step)
		_camp_talk(open, step)
		var awake: Array
		var pairs: Array
		if sim.life.on and not sim.life._cache_met.is_empty(): # (the bonds' pass already found who works near whom this second)
			awake = sim.life._cache_met[0]
			pairs = sim.life._cache_met[1]
		else: # (everyday life off, as in most tests: find them here)
			awake = sim.living().filter(func(u): return not u.sleeping)
			var here := {}
			for u in awake: here[u.id] = true
			pairs = sim.life.pairs_of(awake, float(C["near"]), here, int(C["max_near"]))
		# What each family knows of the open news as bits (BITS a word), so a pair that knows the
		# same is passed over with one xor a word; the news are still gone through in their order.
		var words := (open.size() + BITS - 1) / BITS
		var masks := {} # family id -> PackedInt64Array of words
		for j in open.size():
			for f in news[open[j]]["known"]:
				if not masks.has(f):
					var m := PackedInt64Array()
					m.resize(words)
					masks[f] = m
				masks[f][j / BITS] |= 1 << (j % BITS)
		var none := PackedInt64Array()
		none.resize(words)
		for i in awake.size(): # (each pair once, from the one with the lower id: news may pass either way)
			var u: E.Unit = awake[i]
			if u.dead: continue
			var fu := fam_id(u)
			for o in pairs[i]:
				if o.dead: continue
				var fo := fam_id(o)
				if fo == fu: continue
				var mu: PackedInt64Array = masks.get(fu, none)
				var mo: PackedInt64Array = masks.get(fo, none)
				var differ := false
				for w in words:
					if mu[w] != mo[w]:
						differ = true
						break
				if not differ or _in_talk(u, o): continue # (nothing to tell; or those two talk in private: _private())
				var ru := -1.0 # (worked out once a pair and way, if there is anything to tell)
				var ro := -1.0
				for w in words:
					var diff: int = mu[w] ^ mo[w]
					var b := 0
					while diff != 0:
						if diff & 1:
							var j := w * BITS + b
							var ku: bool = (mu[w] >> b) & 1 == 1
							var listener: E.Unit = o if ku else u
							var r := ro if ku else ru
							if r < 0.0:
								r = rate(listener, u if ku else o)
								if ku: ro = r
								else: ru = r
							if r > 0.0 and randf() < 1.0 - exp(-r * step):
								var learner := fo if ku else fu
								learn(open[j], learner)
								if not masks.has(learner):
									var m := PackedInt64Array()
									m.resize(words)
									masks[learner] = m
								masks[learner][w] |= 1 << b
								if ku: mo = masks[learner]
								else: mu = masks[learner]
						diff >>= 1
						b += 1
	var made := {} # (the grown-ups by family, once a pass for each settlement asked)
	for id in news: _measure(id, made)

## Whether a and b are talking with each other: a conversation (life.gd) or the idle chat.
func _in_talk(a: E.Unit, b: E.Unit) -> bool:
	return (a.talk_with == b.id and b.talk_with == a.id) or int(a.job.get("with", -1)) == b.id or int(b.job.get("with", -1)) == a.id

## The private channel: two talking (a conversation or the idle chat) pass news between them
## alone, either way, at rate.chat x the trust.
func _private(open: Array, step: float) -> void:
	for u in sim.living():
		var o = null
		if u.talk_with > u.id: o = sim.life.talking(u)
		elif u.job.get("type", "") == "life" and int(u.job.get("with", -1)) > u.id: o = sim.unit_by_id(int(u.job["with"]))
		if o == null or o.dead or o.sleeping or not _in_talk(u, o): continue
		var fu := fam_id(u)
		var fo := fam_id(o)
		if fu == fo: continue
		for id in open:
			var k: Dictionary = news[id]["known"]
			var ku := k.has(fu)
			if ku == k.has(fo): continue
			var listener: E.Unit = o if ku else u
			var r := float(C["rate"]["chat"]) * trust(listener, u if ku else o)
			if r > 0.0 and randf() < 1.0 - exp(-r * step): learn(id, fo if ku else fu)

## Camp talk: everyone awake and off work at their home settlement (within camp.r of it, at a
## job of camp.jobs) talks with one other in camp there, picked at random, and may hear from
## them what their family knows at camp.rate x the trust between them.
func _camp_talk(open: Array, step: float) -> void:
	var cc: Dictionary = C["camp"]
	var jobs: Array = cc["jobs"]
	var r := float(cc["r"])
	var camps := {} # settlement -> those in camp there, in the order of sim.living()
	for u in sim.living():
		if u.sleeping or not String(u.job.get("type", "")) in jobs: continue
		var at: Vector2 = sim.settlement_of(u.home)
		if u.pos.distance_to(at) > r: continue
		if camps.has(at): camps[at].append(u)
		else: camps[at] = [u]
	for at in camps:
		var here: Array = camps[at]
		if here.size() < 2: continue
		for u in here:
			var o: E.Unit = here[randi() % here.size()]
			if o == u: continue
			var fu := fam_id(u)
			var fo := fam_id(o)
			if fu == fo: continue
			var t := -1.0
			for id in open:
				var k: Dictionary = news[id]["known"]
				if k.has(fu) or not k.has(fo): continue
				if t < 0.0: t = trust(u, o)
				if t > 0.0 and randf() < 1.0 - exp(-float(cc["rate"]) * t * step): learn(id, fu)

## How many grown-ups each family has among `people`: {family id: n}.
func _grown(people: Array) -> Dictionary:
	var by := {}
	for u in people:
		if u.role == "child": continue
		var f := fam_id(u)
		by[f] = int(by.get(f, 0)) + 1
	return by

## Whom news `id` concerns: the people of the settlement nearest where it happened, or everyone.
func concerns(id: String) -> Array:
	var at: Vector2 = news[id].get("at", Vector2.INF)
	if at == Vector2.INF: return sim.living()
	return sim.people_of(sim.settlement_of(at))

## The share of the grown-ups it concerns whose family knows news `id` (`made`: the grown-ups
## by family already counted this pass, by settlement).
func _measure(id: String, made := {}) -> void:
	var at: Vector2 = news[id].get("at", Vector2.INF)
	var key = sim.settlement_of(at) if at != Vector2.INF else "all"
	if not made.has(key): made[key] = _grown(concerns(id))
	var grown: Dictionary = made[key]
	var k: Dictionary = news[id]["known"]
	var n := 0
	var heard := 0
	for f in grown:
		n += int(grown[f])
		if k.has(f): heard += int(grown[f])
	news[id]["share"] = 1.0 if n == 0 else float(heard) / float(n)
	if not news[id].has("common_t") and common(id):
		news[id]["common_t"] = sim.time
		_logged(news[id]["kind"], sim.time - float(news[id]["t"]))

## Who has heard what, for a game master: each piece of news, its kind, the families that know
## it and the share of the grown-ups they hold.
func summary() -> Dictionary:
	var out := {}
	for id in news:
		var n: Dictionary = news[id]
		out[id] = {"kind": n["kind"], "families": n["known"].keys(), "share": snappedf(float(n["share"]), 0.01)}
	return {"on": on(), "news": out, "spread": spread_stats()}
