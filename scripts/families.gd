## Families (docs/families.md): a person is one life, a family is many. The family owns the
## purse, the goods and the homes (E.Structure.household holds a family's id); the person
## keeps everything that is theirs as a person and still chooses their own work.
##
## Step 1 (families.md §6): families of one. Every person founds a family of their own when
## they join the tribe (founders, newcomers, the newborn), so every rule reads the same
## numbers as when the person was the household. A family's id is its founder's id, which no
## other family can have: the tie-breaks by id and the standing kept by id stay as they were.
## Births into a family, splits and leaving together are the next steps.
##
## Families are founded in the order of sim.units by ensure() (at the start of every tick,
## and before any question about a person), so the founding order is the people's.
extends RefCounted

const E = preload("res://scripts/entities.gd")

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
## had, if any.
func found(u: E.Unit, origin := "") -> E.Family:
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
		if u != null and not u.dead: out.append(u)
	return out

## Whether f still has a living member.
func alive(f: E.Family) -> bool:
	if f == null or f.ended_t >= 0.0: return false
	for id in f.members:
		var u = sim.unit_by_id(int(id))
		if u != null and not u.dead: return true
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

## Once a second: mark the families that have ended.
var _t := 0.0
func update(dt: float) -> void:
	_t += dt
	if _t < 1.0: return
	_t = 0.0
	settle_ended()

## Mark the families whose last member has died or left as ended (once). Returns how many.
func settle_ended() -> int:
	var n := 0
	for f in list:
		if f.ended_t >= 0.0 or alive(f): continue
		_end(f, head(f))
		n += 1
	return n

func _end(f: E.Family, last: E.Unit) -> void:
	f.ended_t = sim.time
	f.end_cause = "left" if last != null and last.gone else "died out"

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
