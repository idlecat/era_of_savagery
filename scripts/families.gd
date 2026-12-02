## Families (docs/families.md): a person is one life, a family is many. The family owns the
## purse, the goods and the homes (E.Structure.household holds a family's id); the person
## keeps everything that is theirs as a person and still chooses their own work.
##
## Step 1 (families.md §6): every founder and newcomer founds a family of their own; a
## family's id is its founder's id, which no other family can have.
## Step 2: a child is born into its parent's family (the parent drawn first from families
## whose own home has room, config/families.json births), takes a share of the parent's
## calling when it comes of age, a new head is chosen when the head dies or leaves, and a
## family whose last member is gone ends, its purse passing to its members' kin.
## Step 3: a crowded family loses a member to a branch of their own (splits(), once a game
## day, config/families.json split); one member alone in despair founds a branch, while a
## family whose head or most of whose grown-ups are in despair leaves together (life.gd).
##
## Families are founded in the order of sim.units by ensure() (at the start of every tick,
## and before any question about a person), so the founding order is the people's.
extends RefCounted

const E = preload("res://scripts/entities.gd")
const Config = preload("res://scripts/config.gd")
const D = preload("res://scripts/data.gd")

var C: Dictionary = Config.load_cfg("families")

var sim
var list: Array = [] # every family, ended ones too, in the order they were founded
var _cache_by_id := {} # family id -> E.Family
var _cache_seen := 0 # how many of sim.units ensure() has looked at

func _init(s) -> void:
	sim = s

## Found a family for everyone who has none yet (new people since the last look), in the
## order of sim.units. Cheap when nobody is new.
func ensure() -> void:
	var us: Array = sim.units
	if _cache_seen > us.size(): _cache_seen = 0 # (the list was replaced: look at it all again)
	while _cache_seen < us.size():
		var u: E.Unit = us[_cache_seen]
		_cache_seen += 1
		if u.family_id < 0 or by_id(u.family_id) == null: found(u)

## Found a family of one for u (its founder and head) and return it. u leaves the family it
## had, if any (it chooses a new head if u was its head).
func found(u: E.Unit, origin := "") -> E.Family:
	var old: E.Family = by_id(u.family_id) if u.family_id >= 0 else null
	var f := E.Family.new()
	f.id = u.id if by_id(u.id) == null else sim.uid() # (the founder's id; a fresh one if theirs is taken)
	f.name = u.name
	f.founder_id = u.id
	f.head_id = u.id
	f.members = [u.id]
	f.origin = origin if origin != "" else ("newcomer" if u.epithet == "Newcomer" else "founder")
	f.founded_t = sim.time
	if u.dead: _end(f, u)
	u.family_id = f.id
	list.append(f)
	_cache_by_id[f.id] = f
	if old != null and old.head_id == u.id and alive(old): succession(old)
	return f

## After a saved game is read in: the lookup tables are of the world it replaced.
func loaded() -> void:
	_cache_by_id = {}
	_cache_seen = 0

## The family with this id (null: none).
func by_id(id: int) -> E.Family:
	if _cache_by_id.size() != list.size():
		_cache_by_id = {}
		for f in list: _cache_by_id[f.id] = f
	return _cache_by_id.get(id)

## u's family (founded now if they have none yet).
func of(u: E.Unit) -> E.Family:
	var f: E.Family = by_id(u.family_id) if u.family_id >= 0 else null
	if f == null:
		ensure()
		f = by_id(u.family_id) if u.family_id >= 0 else null
		if f == null: f = found(u) # (someone not in sim.units: a test's or a lab's person)
	return f

## The living members of f, in the order they joined.
func living_members(f: E.Family) -> Array:
	var out: Array = []
	for id in f.members:
		var u = sim.unit_by_id(int(id))
		if u != null and not u.dead and u.family_id == f.id: out.append(u) # (one who has gone to another family stays in the list, not in the family)
	return out

## Whether f still has a living member.
func alive(f: E.Family) -> bool:
	if f == null or f.ended_t >= 0.0: return false
	for id in f.members:
		var u = sim.unit_by_id(int(id))
		if u != null and not u.dead and u.family_id == f.id: return true
	return false

## Who speaks for f: its head while they live, else its first living member, else (an ended
## family) its last head, for its name.
func head(f: E.Family) -> E.Unit:
	if f == null: return null
	var h = sim.unit_by_id(f.head_id)
	if h != null and not h.dead: return h
	for u in living_members(f): return u
	return h

## Whether f has a grown member (one who works and keeps: not a child).
func has_grown(f: E.Family) -> bool:
	for u in living_members(f):
		if u.role != "child": return true
	return false

## Once a second: mark the families that have ended; once a game day: the splits.
var _t := 0.0
var _split_t := 0.0
func update(dt: float) -> void:
	_t += dt
	_split_t += dt
	if _t < 1.0: return
	_t = 0.0
	settle_ended()
	if _split_t >= D.DAY_LEN:
		_split_t = 0.0
		splits()

## How many beds the homes f owns hold (built ones; a family with none counts split.homeless_beds).
func beds_of(f: E.Family) -> int:
	var n := 0
	var any := false
	for s in sim.our_built():
		if s.household == f.id and sim.soc.is_home(s.type):
			n += int(D.STRUCTURES[s.type].get("cap", 0))
			any = true
	return n if any else int(C["split"]["homeless_beds"])

## Whether a home of f's own is being built or enlarged (room is coming: nobody splits off).
func room_coming(f: E.Family) -> bool:
	for s in sim.structures:
		if s.household == f.id and sim.ours(s) and (not s.built or s.reno): return true
	return false

## The day's splits (config/families.json split): in each crowded family, the grown member
## most likely to go (the worst bond with the head; ties to who joined first) leaves for a
## branch at the day's chance. Returns the branches founded.
func splits() -> Array:
	var out: Array = []
	var sc: Dictionary = C["split"]
	for f in list.duplicate():
		if f.ended_t >= 0.0: continue
		var ms := living_members(f)
		if ms.size() < int(sc["min_members"]): continue
		var over := ms.size() - beds_of(f)
		if over <= 0 or room_coming(f): continue
		var h := head(f)
		var who: E.Unit = null
		var wmax := 0.0
		for u in ms:
			if u == h or u.role != "" or u.title != "": continue
			var w: float = 1.0 - float(sc["bond_hold"]) * float(u.bonds.get(h.id, 0.0)) / 100.0 if h != null else 1.0
			if w > wmax:
				wmax = w
				who = u
		if who == null: continue
		var p := clampf(float(sc["chance"]) * float(mini(over, int(sc["max_over"]))) * wmax, 0.0, 1.0)
		if randf() < p: out.append(split(who))
	return out

## u leaves their family for a branch of their own, with their young children and what the
## ledger says they brought (at most split.most of the purse). Returns the branch. The verb a
## dilemma or a game master would use (step 4 gives it its story action).
func split(u: E.Unit) -> E.Family:
	var f := of(u)
	var kids: Array = living_members(f).filter(func(m): return m.role == "child" and m.parent_id == u.id)
	var share := clampf(float(f.brought.get(u.id, 0.0)), 0.0, maxf(0.0, f.purse) * float(C["split"]["most"]))
	var b := found(u, "born")
	b.parent_family = f.id
	f.purse -= share
	f.brought[u.id] = float(f.brought.get(u.id, 0.0)) - share
	b.purse = share
	b.brought[u.id] = share
	for k in kids: join(k, b)
	f.history.append({"t": sim.time, "what": "split", "who": u.id, "to": b.id})
	b.history.append({"t": sim.time, "what": "founded", "from": f.id})
	sim.add_log(sim.tr("%s leaves the house of %s to keep a hearth of their own.") % [sim.tr(u.name), sim.tr(f.name)], "folk", [u])
	return b

## Whether most of f's grown members are in despair (spirits under life.json leave.below).
func most_in_despair(f: E.Family) -> bool:
	var grown := 0
	var low := 0
	for u in living_members(f):
		if u.role == "child": continue
		grown += 1
		if u.morale < float(sim.life.C["leave"]["below"]): low += 1
	return grown > 0 and low * 2 > grown

## Mark the families whose last member has died or left as ended (once), and give a family
## whose head is gone a new one. Returns how many ended.
func settle_ended() -> int:
	var n := 0
	for f in list:
		if f.ended_t >= 0.0: continue
		var ms := living_members(f)
		if ms.is_empty():
			_end(f, head(f))
			n += 1
			continue
		var h = sim.unit_by_id(f.head_id)
		if h == null or h.dead: succession(f, ms)
	return n

## The member who speaks for f after its head (config/families.json head): the grown member
## with the highest score, ties to who joined first; only children left, the first of them.
func next_head(f: E.Family, ms: Array = []) -> E.Unit:
	if ms.is_empty(): ms = living_members(f)
	var hc: Dictionary = C["head"]
	var best: E.Unit = null
	var best_s := -INF
	for u in ms:
		if u.role == "child": continue
		var sc := 0.0
		for k in u.skills: sc += float(u.lv(k)) * float(hc["per_level"])
		if u.title != "": sc += float(hc["office"])
		if u.career != "": sc += float(hc["career"])
		if sc > best_s: # (strictly: a tie stays with who joined first)
			best = u
			best_s = sc
	if best == null and not ms.is_empty(): best = ms[0]
	return best

## A new head for f (its head died or left).
func succession(f: E.Family, ms: Array = []) -> E.Unit:
	var h := next_head(f, ms)
	if h == null: return null
	f.head_id = h.id
	f.history.append({"t": sim.time, "what": "head", "who": h.id})
	return h

func _end(f: E.Family, last: E.Unit) -> void:
	f.ended_t = sim.time
	f.end_cause = "left" if last != null and last.gone else "died out"
	f.history.append({"t": sim.time, "what": "ended"})
	var heir := heir_of(f)
	if f.purse > 0.0:
		if heir != null:
			heir.purse += f.purse
			heir.history.append({"t": sim.time, "what": "inherited", "from": f.id})
		else: sim.soc.public_purse += f.purse
		f.purse = 0.0
	if f.members.size() < int(C["end"]["chronicle_min"]) or last == null: return
	var nm: String = sim.tr(f.name)
	var line: String = (sim.tr("The house of %s has left the tribe.") if f.end_cause == "left" else sim.tr("The house of %s has died out.")) % nm
	var hh = head(heir) if heir != null else null
	if hh != null: line += " " + sim.tr("What it had passes to the house of %s.") % sim.tr(heir.name)
	sim.add_log(line, "story", [hh] if hh != null else [])

## Who inherits from f when it ends: the living family of the first living kin of its members,
## in the order they joined (kin by id within each), else null (the commons).
func heir_of(f: E.Family) -> E.Family:
	for id in f.members:
		var m = sim.unit_by_id(int(id))
		if m == null: continue
		var kin: Array = sim.life.kin_of(m)
		kin.sort_custom(func(a, b): return a.id < b.id)
		for k in kin:
			var kf := of(k)
			if kf != f and alive(kf): return kf
	return null

## u joins family f (born into it, or an explicit act: adoption, a game master). They leave
## the family they had; a family left empty ends at its next settling.
func join(u: E.Unit, f: E.Family) -> void:
	if f == null: return
	var old: E.Family = by_id(u.family_id) if u.family_id >= 0 else null
	if old == f: return
	if old != null and old.head_id == u.id:
		var rest: Array = living_members(old).filter(func(m): return m != u)
		if not rest.is_empty():
			u.family_id = f.id # (first, so they aren't their old family's next head)
			succession(old, rest)
	u.family_id = f.id
	if not u.id in f.members: f.members.append(u.id)

## Who a child is born to, from the grown-ups who may be its parent (config/families.json
## births): a parent whose family's own home has a free bed is `room` times as likely.
func pick_parent(parents: Array) -> E.Unit:
	if parents.is_empty(): return null
	var room := float(C["births"]["room"])
	var lives: Dictionary = sim.soc.residents()
	var ws: Array = []
	var tot := 0.0
	for u in parents:
		var h: E.Structure = sim.soc.home_owned(u)
		var w := room if h != null and int(lives.get(h.id, 0)) < int(D.STRUCTURES[h.type].get("cap", 0)) else 1.0
		ws.append(w)
		tot += w
	var r := randf() * tot
	for i in parents.size():
		r -= float(ws[i])
		if r < 0.0: return parents[i]
	return parents[-1]

## A child who comes of age takes a share of their parent's calling (config/families.json
## calling_share).
func on_come_of_age(u: E.Unit) -> void:
	var p = sim.unit_by_id(u.parent_id) if u.parent_id >= 0 else null
	if p == null: return
	var k := float(C["calling_share"])
	for c in p.calling: u.calling[c] = float(u.calling.get(c, 0.0)) + float(p.calling[c]) * k

## Book `amount` into f's ledger for member u (what they brought in; negative: spent on them).
func note_brought(f: E.Family, u: E.Unit, amount: float) -> void:
	if u != null: f.brought[u.id] = float(f.brought.get(u.id, 0.0)) + amount

## The households: the living families with a grown member, each once, in the order of their
## first grown member in sim.living() (who earns, buys and is counted in the spread).
func households() -> Array:
	var out: Array = []
	var seen := {}
	for u in sim.living():
		if u.role == "child": continue
		var f := of(u)
		if seen.has(f.id): continue
		seen[f.id] = true
		out.append(f)
	return out

## For a game master: how many families live and have ended, their sizes, and the largest and
## richest few (capped, so it stays small in a city).
func summary(top := 5) -> Dictionary:
	ensure()
	var live: Array = list.filter(func(f): return alive(f))
	var sizes := {}
	for f in live: sizes[f.id] = living_members(f).size()
	var row := func(f: E.Family) -> Dictionary:
		var h := head(f)
		return {"id": f.id, "name": f.name, "head": h.name if h != null else "", "size": int(sizes.get(f.id, 0)),
			"purse": snappedf(f.purse, 0.1), "homes": sim.structures.filter(func(s): return s.household == f.id and s.built and sim.ours(s)).size(), "origin": f.origin}
	var by_size: Array = live.duplicate()
	by_size.sort_custom(func(a, b): return int(sizes[a.id]) > int(sizes[b.id]) or (int(sizes[a.id]) == int(sizes[b.id]) and a.id < b.id))
	var by_purse: Array = live.duplicate()
	by_purse.sort_custom(func(a, b): return a.purse > b.purse or (a.purse == b.purse and a.id < b.id))
	var tot := 0
	for id in sizes: tot += int(sizes[id])
	return {"living": live.size(), "ended": list.size() - live.size(), "people": tot,
		"mean_size": float(tot) / maxf(1.0, float(live.size())),
		"largest": by_size.slice(0, top).map(row), "richest": by_purse.slice(0, top).map(row)}

## An old save made before families: each person founds a family of one, taking with them
## the purse and goods they held (`legacy`: unit -> {"purse", "goods"} as the save had them).
## The homes' owners were people's ids, which are now their families' ids, so they stand.
func convert_old(legacy: Dictionary) -> void:
	list = [] # (the families of the fresh game the save was loaded into)
	_cache_by_id = {}
	_cache_seen = 0
	for u in sim.units: u.family_id = -1
	ensure()
	for u in legacy:
		if not u is E.Unit: continue
		var f := of(u)
		var old: Dictionary = legacy[u]
		f.purse = float(old.get("purse", 0.0))
		var g = old.get("goods", {})
		if g is Dictionary: f.goods = g.duplicate()
