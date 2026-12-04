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
## Step 4: the player and the game master. A family's colour is its members' clothes (a branch
## takes a shade of its parent's); a crowded big house asks the chieftain before a member
## leaves it (the `family_split` dilemma), and a house whose heir is unclear asks who speaks
## for it (`family_heir`); story actions found_family, family_split, join_family and
## family_head, and the condition `family` (holds()), are the verbs a game master uses.
## Step 7: marriage and alliances (§4.8). Two unmarried grown-ups of different families whose
## bond has stayed high for some days may wed (marriages(), once a game day, config/families.json
## marriage): they are kin to each other, and their families' alliance (E.Family.ties) rises.
## Nobody moves and nothing merges. A match across a feud asks the chieftain (family_marriage).
## Allied members bond faster at work, come to each other's defence, and an allied family is
## the heir of last resort. Alliances drift toward what the living marriages hold up.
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
var pending := "" # "family_split" / "family_heir": a family's question for the chieftain (sim.check_events)
var pending_vars := {} # the dilemma's names: person, house, who (and rival, rival_who for an heir)
var asked_day := -1000 # the day a family's question was last put
var courting := {} # "lo:hi" (two people's ids) -> the day their bond first stood at marriage.bond (marriages())
var _cache_allied := {} # Vector2i(lo, hi) family ids -> true for the allied pairs (rebuilt when ties change)
var _cache_allied_ver := -1
var ties_ver := 0 # bumped at every change of a tie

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
	f.color = branch_colour(u.color, f.id) if f.origin == "born" else u.color # (a branch wears a shade of the house it came from)
	if f.origin == "born": u.color = f.color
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
	for f in list: # (a save from before families had colours: the founder's)
		if f.color.a > 0.0: continue
		var fu = sim.unit_by_id(f.founder_id)
		f.color = fu.color if fu != null else Color(0.7, 0.7, 0.7)

## A branch's colour: a shade of its parent's (config/families.json colours), turned one way or
## the other by the branch's id, so branches of one house read as kin and still apart.
func branch_colour(c: Color, id: int) -> Color:
	var cc: Dictionary = C["colours"]
	var k := hash(id)
	var dh := float(cc["hue"]) * (1.0 if k % 2 == 0 else -1.0)
	var dv := float(cc["value"]) * (1.0 if (k / 2) % 2 == 0 else -1.0)
	return Color.from_hsv(fposmod(c.h + dh, 1.0), c.s, clampf(c.v + dv, 0.25, 0.95))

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
		drift_ties()
		marriages()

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
		if randf() < p and not _ask_split(f, who, ms):
			out.append(split(who))
	return out

## A big house's split is the chieftain's question (the `family_split` dilemma, asked at most
## once in ask.every_days, for a family of at least ask.split_min): true if it was put.
func _ask_split(f: E.Family, u: E.Unit, ms: Array) -> bool:
	if not _may_ask() or ms.size() < int(C["ask"]["split_min"]): return false
	pending = "family_split"
	var h := head(f)
	pending_vars = {"person": sim.tr(u.name), "house": sim.tr(f.name), "who": "id:%d" % u.id, "head_who": "id:%d" % (h.id if h != null else -1)}
	asked_day = sim.day()
	return true

## Whether a family's question may be put now (none waiting, the last ask.every_days ago).
func _may_ask() -> bool:
	return pending == "" and sim.day() - asked_day >= int(C["ask"]["every_days"]) and sim.DILEMMAS.has("family_split")

## u leaves their family for a branch of their own, with their young children and (`take`) what
## the ledger says they brought (at most split.most of the purse). Returns the branch; one
## alone in their family stays as they are. The verb of the story actions family_split
## (take) and found_family (nothing taken).
func split(u: E.Unit, take := true) -> E.Family:
	var f := of(u)
	if living_members(f).size() <= 1: return f
	var kids: Array = living_members(f).filter(func(m): return m.role == "child" and m.parent_id == u.id)
	var share := clampf(float(f.brought.get(u.id, 0.0)), 0.0, maxf(0.0, f.purse) * float(C["split"]["most"])) if take else 0.0
	var b := found(u, "born")
	b.parent_family = f.id
	sim.gossip.inherit(f.id, b.id) # (a branch takes what the house knew)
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
		if h == null or h.dead: succession(f, ms, true)
	return n

## The member who speaks for f after its head (config/families.json head): the grown member
## with the highest score, ties to who joined first; only children left, the first of them.
func next_head(f: E.Family, ms: Array = []) -> E.Unit:
	if ms.is_empty(): ms = living_members(f)
	var best: E.Unit = null
	var best_s := -INF
	for u in ms:
		if u.role == "child": continue
		var sc := head_score(u)
		if sc > best_s: # (strictly: a tie stays with who joined first)
			best = u
			best_s = sc
	if best == null and not ms.is_empty(): best = ms[0]
	return best

## How fit u is to speak for their family (config/families.json head).
func head_score(u: E.Unit) -> float:
	var hc: Dictionary = C["head"]
	var sc := 0.0
	for k in u.skills: sc += float(u.lv(k)) * float(hc["per_level"])
	if u.title != "": sc += float(hc["office"])
	if u.career != "": sc += float(hc["career"])
	return sc

## A new head for f (its head died or left). With `ask`, an heir who is unclear (another
## grown member within head.dispute_margin of the new head) is the chieftain's question.
func succession(f: E.Family, ms: Array = [], ask := false) -> E.Unit:
	if ms.is_empty(): ms = living_members(f)
	var h := next_head(f, ms)
	if h == null: return null
	set_head(f, h)
	if ask: _ask_heir(f, h, ms)
	return h

## h speaks for f from now on (the verb of the story action family_head).
func set_head(f: E.Family, h: E.Unit) -> void:
	if f == null or h == null or h.dead or h.family_id != f.id or f.head_id == h.id: return
	f.head_id = h.id
	f.history.append({"t": sim.time, "what": "head", "who": h.id})

## The `family_heir` dilemma, if another grown member's claim is close to the new head's and
## the house has at least ask.heir_min members.
func _ask_heir(f: E.Family, h: E.Unit, ms: Array) -> void:
	if not _may_ask() or ms.size() < int(C["ask"]["heir_min"]): return
	var hs := head_score(h)
	var rival: E.Unit = null
	var rs := -INF
	for u in ms:
		if u == h or u.role == "child": continue
		var sc := head_score(u)
		if sc > rs:
			rival = u
			rs = sc
	if rival == null or hs - rs > float(C["head"]["dispute_margin"]): return
	pending = "family_heir"
	pending_vars = {"person": sim.tr(h.name), "rival": sim.tr(rival.name), "house": sim.tr(f.name), "who": "id:%d" % h.id, "rival_who": "id:%d" % rival.id}
	asked_day = sim.day()

# ------------------------------------------------------------ the chieftain's questions
func owns_event(id: String) -> bool: return id in ["family_split", "family_heir", "family_marriage"]

func event_def(id: String) -> Dictionary:
	return sim.story.dilemma_view(sim.DILEMMAS[id], pending_vars)

func resolve(id: String, idx: int) -> String:
	var r: Dictionary = sim.story.dilemma_choose(sim.DILEMMAS[id], idx, pending_vars)
	pending_vars = {}
	return r["text"]

# ------------------------------------------------------------ for a game master
## u joins the family of `to` (an adoption: the story action join_family), with a history line.
func adopt(u: E.Unit, to: E.Unit) -> void:
	if u == null or to == null or u.dead or to.dead: return
	var f := of(to)
	if u.family_id == f.id: return
	var old := of(u)
	join(u, f)
	f.history.append({"t": sim.time, "what": "joined", "who": u.id, "from": old.id})
	sim.add_log(sim.tr("%s is taken into the house of %s.") % [sim.tr(u.name), sim.tr(f.name)], "folk", [u])

## Whether the condition `family` holds ({key: at least}): living (families), ended, largest
## (the largest family's living members), share (the largest's share of the people, 0..1),
## branches (living families split from another), married (living couples), allied (pairs of
## living families allied). An unknown key never holds.
func holds(w: Dictionary) -> bool:
	var live: Array = list.filter(func(f): return alive(f))
	var have := {"living": float(live.size()), "ended": float(list.size() - live.size()), "largest": 0.0, "share": 0.0,
		"branches": float(live.filter(func(f): return f.parent_family >= 0).size()),
		"married": float(couples().size()), "allied": float(alliances().size())}
	var tot := 0
	for f in live:
		var n := living_members(f).size()
		tot += n
		have["largest"] = maxf(have["largest"], float(n))
	have["share"] = have["largest"] / maxf(1.0, float(tot))
	for k in w:
		if not have.has(k) or float(have[k]) < float(w[k]): return false
	return true

func _end(f: E.Family, last: E.Unit) -> void:
	f.ended_t = sim.time
	f.end_cause = "left" if last != null and last.gone else ("merged" if last != null and not last.dead else "died out") # (merged: its last member was taken into another family)
	f.history.append({"t": sim.time, "what": "ended"})
	var heir := heir_of(f)
	if f.purse > 0.0:
		if heir != null:
			heir.purse += f.purse
			heir.history.append({"t": sim.time, "what": "inherited", "from": f.id})
		else: sim.soc.public_purse += f.purse
		f.purse = 0.0
	if f.members.size() < int(C["end"]["chronicle_min"]) or last == null or f.end_cause == "merged": return
	var nm: String = sim.tr(f.name)
	var line: String = (sim.tr("The house of %s has left the tribe.") if f.end_cause == "left" else sim.tr("The house of %s has died out.")) % nm
	var hh = head(heir) if heir != null else null
	if hh != null: line += " " + sim.tr("What it had passes to the house of %s.") % sim.tr(heir.name)
	sim.add_log(line, "story", [hh] if hh != null else [])

## Who inherits from f when it ends: the living family of the first living kin of its members,
## in the order they joined (kin by id within each; a spouse isn't an heir), else the living
## family most allied with it (allied_at or more; ties by id), else null (the commons).
func heir_of(f: E.Family) -> E.Family:
	for id in f.members:
		var m = sim.unit_by_id(int(id))
		if m == null: continue
		var kin: Array = sim.life.kin_of(m)
		kin.sort_custom(func(a, b): return a.id < b.id)
		for k in kin:
			if k.id == m.spouse_id: continue
			var kf := of(k)
			if kf != f and alive(kf): return kf
	var best: E.Family = null
	var bt := float(C["alliance"]["allied_at"])
	var ids: Array = f.ties.keys()
	ids.sort()
	for oid in ids:
		var o := by_id(int(oid))
		if o != null and o != f and alive(o) and float(f.ties[oid]) >= bt and (best == null or float(f.ties[oid]) > tie(f, best)):
			best = o
	return best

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
	if f.color.a > 0.0: u.color = f.color # (they wear their family's colour)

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
	var row := func(f: E.Family) -> Dictionary: return row_of(f, int(sizes.get(f.id, 0)))
	var by_size: Array = live.duplicate()
	by_size.sort_custom(func(a, b): return int(sizes[a.id]) > int(sizes[b.id]) or (int(sizes[a.id]) == int(sizes[b.id]) and a.id < b.id))
	var by_purse: Array = live.duplicate()
	by_purse.sort_custom(func(a, b): return a.purse > b.purse or (a.purse == b.purse and a.id < b.id))
	var tot := 0
	for id in sizes: tot += int(sizes[id])
	return {"living": live.size(), "ended": list.size() - live.size(), "people": tot,
		"mean_size": float(tot) / maxf(1.0, float(live.size())),
		"largest": by_size.slice(0, top).map(row), "richest": by_purse.slice(0, top).map(row),
		"asking": pending, "married": couples().size(), "alliances": alliances().slice(0, top * 2)}

## One family as a plain row: id, name, head (name and id), size, purse, homes, origin, the
## family it split from, its colour, the living families allied with it.
func row_of(f: E.Family, size := -1) -> Dictionary:
	var h := head(f)
	return {"id": f.id, "name": f.name, "head": h.name if h != null else "", "head_id": h.id if h != null else -1,
		"size": size if size >= 0 else living_members(f).size(), "purse": snappedf(f.purse, 0.1),
		"homes": homes_of(f).size(), "origin": f.origin, "branch_of": f.parent_family, "color": f.color.to_html(false),
		"allies": allies_of(f).map(func(o): return o.id)}

## The homes and workshops f owns (built, ours).
func homes_of(f: E.Family) -> Array:
	return sim.our_built().filter(func(s): return s.household == f.id)

## The living families, largest first (ties: the older), at most `top` (0: all): the HUD's list.
func ranked(top := 0) -> Array:
	var live: Array = list.filter(func(f): return alive(f))
	var sizes := {}
	for f in live: sizes[f.id] = living_members(f).size()
	live.sort_custom(func(a, b): return int(sizes[a.id]) > int(sizes[b.id]) or (int(sizes[a.id]) == int(sizes[b.id]) and a.id < b.id))
	return live if top <= 0 else live.slice(0, top)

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

# ------------------------------------------------------------ marriage and alliances (step 7)
## The alliance between two families, -100..100 (0 for none, or the same family).
func tie(a: E.Family, b: E.Family) -> float:
	if a == null or b == null or a == b: return 0.0
	return float(a.ties.get(b.id, 0.0))

## Set the alliance between two families (both ways, clamped); 0 forgets it.
func set_tie(a: E.Family, b: E.Family, v: float) -> void:
	if a == null or b == null or a == b: return
	v = clampf(v, -100.0, 100.0)
	if absf(v) < 0.01:
		a.ties.erase(b.id)
		b.ties.erase(a.id)
	else:
		a.ties[b.id] = v
		b.ties[a.id] = v
	ties_ver += 1

## Change the alliance between two families: the verb of marriages, quarrels and the story
## action `ally`.
func add_tie(a: E.Family, b: E.Family, d: float) -> void:
	set_tie(a, b, tie(a, b) + d)

## Whether the families with these ids are allied (alliance.allied_at or more): a table, for the
## bonds' pass (life.gd) that asks it of thousands of pairs a second.
func allied_ids(fa: int, fb: int) -> bool:
	if fa == fb or fa < 0 or fb < 0: return false
	if _cache_allied_ver != ties_ver:
		_cache_allied_ver = ties_ver
		_cache_allied = {}
		var at := float(C["alliance"]["allied_at"])
		for f in list:
			for oid in f.ties:
				if float(f.ties[oid]) >= at: _cache_allied[Vector2i(mini(f.id, int(oid)), maxi(f.id, int(oid)))] = true
	return _cache_allied.has(Vector2i(mini(fa, fb), maxi(fa, fb)))

## Whether a's family and b's are allied (two people of the same family are not: they are kin).
func allied(a: E.Unit, b: E.Unit) -> bool:
	return a != null and b != null and allied_ids(a.family_id, b.family_id)

## The living families allied with f, the most allied first (ties by id).
func allies_of(f: E.Family) -> Array:
	var out: Array = []
	for oid in f.ties:
		var o := by_id(int(oid))
		if o != null and alive(o) and allied_ids(f.id, o.id): out.append(o)
	out.sort_custom(func(x, y): return tie(f, x) > tie(f, y) or (tie(f, x) == tie(f, y) and x.id < y.id))
	return out

## The pairs of living families allied, as rows {a, b, tie} (a < b), strongest first.
func alliances() -> Array:
	var out: Array = []
	for f in list:
		if not alive(f): continue
		for oid in f.ties:
			if int(oid) <= f.id or not allied_ids(f.id, int(oid)): continue
			var o := by_id(int(oid))
			if o != null and alive(o): out.append({"a": f.id, "b": o.id, "tie": snappedf(float(f.ties[oid]), 0.1)})
	out.sort_custom(func(x, y): return x["tie"] > y["tie"] or (x["tie"] == y["tie"] and (x["a"] < y["a"] or (x["a"] == y["a"] and x["b"] < y["b"]))))
	return out

## u's spouse while both live (null: unmarried, or widowed).
func spouse_of(u: E.Unit) -> E.Unit:
	if u == null or u.spouse_id < 0 or u.dead: return null
	var s = sim.unit_by_id(u.spouse_id)
	return s if s != null and not s.dead and s.spouse_id == u.id else null

## The living couples, as [a, b] with a's id the lower, in the order of the people.
func couples() -> Array:
	var out: Array = []
	for u in sim.living():
		var s := spouse_of(u)
		if s != null and u.id < s.id: out.append([u, s])
	return out

## Why a and b may not wed ("" = they may): both grown and living, unmarried, of different
## families, not kin, nor children of the same parent.
func why_not_wed(a: E.Unit, b: E.Unit) -> String:
	if a == null or b == null or a == b or a.dead or b.dead: return "who"
	if a.role == "child" or b.role == "child": return "child"
	if spouse_of(a) != null or spouse_of(b) != null: return "married"
	if a.family_id == b.family_id: return "family"
	if sim.life.kin(a, b) or (a.parent_id >= 0 and a.parent_id == b.parent_id): return "kin"
	return ""

## a and b wed (the story action `marry`, a match, the chieftain's blessing): they are kin to
## each other from now on, their families' alliance rises by marriage.ally and their morale by
## marriage.morale; a chronicle line, a memory each and a history line in both families.
## Nobody moves. Returns false if they may not (why_not_wed()).
func marry(a: E.Unit, b: E.Unit) -> bool:
	ensure()
	if why_not_wed(a, b) != "": return false
	var mc: Dictionary = C["marriage"]
	a.spouse_id = b.id
	b.spouse_id = a.id
	courting.erase(_pair_key(a, b))
	var fa := of(a)
	var fb := of(b)
	add_tie(fa, fb, float(mc["ally"]))
	for p in [[a, b, fa, fb], [b, a, fb, fa]]:
		p[0].morale = clampf(p[0].morale + float(mc["morale"]), 0.0, 100.0)
		sim.remember(p[0], sim.tr("married %s of the house of %s on Day %d") % [sim.tr(p[1].name), sim.tr(p[3].name), sim.day()], 7, "married", [p[1]])
		p[2].history.append({"t": sim.time, "what": "married", "who": p[0].id, "to": p[1].id, "with": p[3].id})
	sim.add_log(sim.tr("%s of the house of %s and %s of the house of %s are wed.") % [sim.tr(a.name), sim.tr(fa.name), sim.tr(b.name), sim.tr(fb.name)], "story", [a, b])
	return true

## The marriage of u ends while both live (the story action `divorce`, a game master's only):
## no longer kin; the alliance stays where it is and drifts as alliances do.
func divorce(u: E.Unit) -> bool:
	var s := spouse_of(u)
	if s == null: return false
	u.spouse_id = -1
	s.spouse_id = -1
	return true

## Once a game day: who may wed. A pair whose bond has stood at marriage.bond or more for
## marriage.days days weds with marriage.chance; across a feud (their families' alliance at
## feud_at or under) the chieftain is asked with the storyteller on, and with it off they don't.
func marriages() -> Array:
	var mc: Dictionary = C["marriage"]
	var need := float(mc["bond"])
	var seen := {}
	var out: Array = []
	for u in sim.living():
		if u.role == "child" or spouse_of(u) != null: continue
		var ids: Array = u.bonds.keys()
		ids.sort()
		for oid in ids:
			if int(oid) <= u.id or float(u.bonds[oid]) < need: continue
			var o = sim.unit_by_id(int(oid))
			if o == null or why_not_wed(u, o) != "": continue
			var k := _pair_key(u, o)
			seen[k] = true
			if not courting.has(k): courting[k] = sim.day()
			if sim.day() - int(courting[k]) < int(mc["days"]) or randf() >= float(mc["chance"]): continue
			if spouse_of(u) != null or spouse_of(o) != null: continue # (one of them wed today already)
			if tie(of(u), of(o)) <= float(mc["feud_at"]):
				if sim.storyteller: _ask_marriage(u, o)
				continue
			if marry(u, o): out.append([u, o])
			break
	for k in courting.keys():
		if not seen.has(k): courting.erase(k)
	return out

func _pair_key(a: E.Unit, b: E.Unit) -> String: return "%d:%d" % [mini(a.id, b.id), maxi(a.id, b.id)]

func _ask_marriage(a: E.Unit, b: E.Unit) -> void:
	if not _may_ask() or not sim.DILEMMAS.has("family_marriage"): return
	pending = "family_marriage"
	pending_vars = {"person": sim.tr(a.name), "spouse": sim.tr(b.name), "house": sim.tr(of(a).name), "other_house": sim.tr(of(b).name),
		"who": "id:%d" % a.id, "spouse_who": "id:%d" % b.id}
	asked_day = sim.day()

## Once a game day: each alliance drifts alliance.fade toward alliance.hold x the living
## marriages between the two families (a marriage holds it up; when a spouse dies it fades).
func drift_ties() -> void:
	var ac: Dictionary = C["alliance"]
	var held := {}
	for c in couples():
		var k := Vector2i(mini(c[0].family_id, c[1].family_id), maxi(c[0].family_id, c[1].family_id))
		held[k] = int(held.get(k, 0)) + 1
	for f in list:
		var ids: Array = f.ties.keys()
		ids.sort()
		for oid in ids:
			if int(oid) <= f.id: continue
			var o := by_id(int(oid))
			if o == null: continue
			var v := tie(f, o)
			var to := float(ac["hold"]) * int(held.get(Vector2i(f.id, int(oid)), 0))
			if v > to: set_tie(f, o, maxf(to, v - float(ac["fade"])))
			elif v < to: set_tie(f, o, minf(to, v + float(ac["fade"])))

## A quarrel between a and b (life.gd) wears their families' alliance by alliance.quarrel.
func on_quarrel(a: E.Unit, b: E.Unit) -> void:
	if a == null or b == null or a.family_id == b.family_id: return
	add_tie(of(a), of(b), -float(C["alliance"]["quarrel"]))
