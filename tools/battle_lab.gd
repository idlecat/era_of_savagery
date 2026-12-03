extends SceneTree
## The battle lab (docs/battle.md §7.2): plays many seeded fights per matchup with the game's
## rules (tools/battle_bench.gd) and prints the distribution of what happened, not one result.
##
##   $GODOT --headless --path . --script res://tools/battle_lab.gd -- [--runs=40] [--matchups=even,strong,weak,split,focus,chief,fire] [--dt=0.05] [--seed=1]
##
## A matchup is a set of bench options; each row prints how often we won, lost or neither,
## the mean length, the dead a side, breaks and rallies a fight, the causes of breaks, and
## any invariant breached (there must be none).

const Bench = preload("res://tools/battle_bench.gd")

const MATCHUPS := {
	"even": {"ours": 6, "theirs": 6, "their_leader": false},
	"led": {"ours": 6, "theirs": 6, "chief": true},
	"strong": {"ours": 8, "theirs": 5, "their_leader": false},
	"weak": {"ours": 5, "theirs": 8, "their_leader": false},
	"split": {"ours": 10, "theirs": 10, "split": true, "focus": true, "their_leader": false},
	"chief": {"ours": 6, "theirs": 6, "chief": true, "their_leader": false},
	"fire": {"ours": 6, "theirs": 6, "near_fire": true, "their_leader": false},
	"line": {"ours": 6, "theirs": 6, "their_leader": false, "formation": {"ours": "line", "clan": "swarm"}},
	"swarm": {"ours": 6, "theirs": 6, "their_leader": false, "formation": {"ours": "swarm", "clan": "line"}},
	"lines": {"ours": 6, "theirs": 6, "their_leader": false, "formation": {"ours": "line", "clan": "line"}},
	"tired": {"ours": 6, "theirs": 6, "their_leader": false, "their_stamina": 0.3},
	"head": {"ours": 8, "theirs": 6, "their_leader": false, "formation": {"clan": "line"}},
	"pincer": {"ours": 8, "theirs": 6, "their_leader": false, "formation": {"clan": "line"}, "pincer": true},
	# phase 3: command and ground
	"ford_hold": {"ours": 4, "theirs": 8, "their_leader": false, "at_ford": true, "hold": true, "formation": {"ours": "line"}},
	"open_hold": {"ours": 4, "theirs": 8, "their_leader": false, "hold": true, "formation": {"ours": "line"}},
	"reserve_held": {"ours": 6, "theirs": 9, "their_leader": false, "chief": true, "reserve": 3},
	"reserve_now": {"ours": 6, "theirs": 9, "their_leader": false, "chief": true, "reserve": 3, "reserve_now": true},
	"weak_chief": {"ours": 5, "theirs": 8, "their_leader": false, "chief": true},
	"m_cmd": {"mirror": true, "ours": 6, "theirs": 6, "their_leader": false, "chief": true, "formation": {"ours": "swarm", "clan": "swarm"}},
	# phase 4: the charge, the set spear, the rear guard, duels, last stands (mirror: the rules alone)
	"m_braced": {"mirror": true, "ours": 6, "theirs": 6, "their_leader": false, "our_weapon": "spear", "a_hold": true, "formation": {"ours": "line", "clan": "swarm"}},
	"m_spears_move": {"mirror": true, "ours": 6, "theirs": 6, "their_leader": false, "our_weapon": "spear", "formation": {"ours": "line", "clan": "swarm"}},
	"m_clubs_hold": {"mirror": true, "ours": 6, "theirs": 6, "their_leader": false, "a_hold": true, "formation": {"ours": "line", "clan": "swarm"}},
	"m_leave": {"mirror": true, "ours": 8, "theirs": 6, "their_leader": false, "leave_at": 5.0},
	"m_leave_norear": {"mirror": true, "ours": 8, "theirs": 6, "their_leader": false, "leave_at": 5.0, "no_rear": true},
	"m_duel": {"mirror": true, "ours": 6, "theirs": 6, "their_leader": false, "era": 2, "formation": {"ours": "swarm", "clan": "swarm"}},
	# phase 6: the wounded
	"m_wounds": {"mirror": true, "ours": 6, "theirs": 6, "their_leader": false, "wounds": true},
	"wounds": {"ours": 6, "theirs": 6, "their_leader": false, "wounds": true},
	"weak_wounds": {"ours": 5, "theirs": 8, "their_leader": false, "wounds": true},
	"wolves": {"ours": 4, "theirs": 4, "wolves": true},
	"wolves_old": {"ours": 4, "theirs": 4, "wolves": true, "battle": false},
	# the saber-tooth: hunt.gd's muster, then the battle (the _old rows: hunt.gd's ring, before)
	"tiger2": {"ours": 2, "theirs": 1, "tiger": true},
	"tiger3": {"ours": 3, "theirs": 1, "tiger": true},
	"tiger5": {"ours": 5, "theirs": 1, "tiger": true},
	"tiger2_old": {"ours": 2, "theirs": 1, "tiger": true, "battle": false},
	"tiger3_old": {"ours": 3, "theirs": 1, "tiger": true, "battle": false},
	"tiger5_old": {"ours": 5, "theirs": 1, "tiger": true, "battle": false},
	# mirror fights: two clans' bands alike, through the same code: the battle rules alone (docs/battle.md §7.2)
	"m_even": {"mirror": true, "ours": 6, "theirs": 6, "their_leader": false},
	"m_even_last": {"mirror": true, "a_last": true, "ours": 6, "theirs": 6, "their_leader": false},
	"m_even_swap": {"mirror": true, "swap": true, "ours": 6, "theirs": 6, "their_leader": false},
	"m_strong": {"mirror": true, "ours": 8, "theirs": 5, "their_leader": false},
	"m_lines": {"mirror": true, "ours": 6, "theirs": 6, "their_leader": false, "formation": {"ours": "line", "clan": "line"}},
	"m_line": {"mirror": true, "ours": 6, "theirs": 6, "their_leader": false, "formation": {"ours": "line", "clan": "swarm"}},
	"m_swarm": {"mirror": true, "ours": 6, "theirs": 6, "their_leader": false, "formation": {"ours": "swarm", "clan": "line"}},
	"m_led": {"mirror": true, "ours": 6, "theirs": 6, "chief": true, "formation": {"ours": "swarm", "clan": "swarm"}},
	"m_tired": {"mirror": true, "ours": 6, "theirs": 6, "their_leader": false, "their_stamina": 0.3},
	"m_head": {"mirror": true, "ours": 8, "theirs": 6, "their_leader": false, "formation": {"clan": "line"}},
	"m_pincer": {"mirror": true, "ours": 8, "theirs": 6, "their_leader": false, "formation": {"clan": "line"}, "pincer": true},
}

func _initialize() -> void:
	var args := {}
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--") and "=" in a: args[a.substr(2, a.find("=") - 2)] = a.substr(a.find("=") + 1)
	var runs := int(args.get("runs", "40"))
	var s0 := int(args.get("seed", "1"))
	var dts: Array = String(args.get("dt", "0.05")).split(",")
	var names: Array = String(args.get("matchups", ",".join(MATCHUPS.keys()))).split(",")
	if args.has("trace"):
		var o: Dictionary = MATCHUPS[String(args["trace"])].duplicate()
		o["seed"] = s0
		o["verbose"] = true
		var r := Bench.fight(o)
		r.erase("events")
		print(r)
		quit(0)
		return
	for nm in names:
		if not MATCHUPS.has(nm):
			print("no matchup %s" % nm)
			continue
		for dts_s in dts:
			var o: Dictionary = MATCHUPS[nm].duplicate()
			o["dt"] = float(dts_s)
			print(row(nm, o, runs, s0))
	quit(0)

## Plays `runs` fights of options `o` from seeds s0.. and returns the summary line.
static func row(nm: String, o: Dictionary, runs: int, s0: int) -> String:
	var st := stats(o, runs, s0)
	var line := "%-10s dt=%.3f  won %3d%%  lost %3d%%  none %3d%%  secs %5.1f  dead us %.1f them %.1f  breaks %.1f (ours %.1f)  rallies %.2f  held-while-broke %d%%  why %s  errors %d" % [
		nm, float(o.get("dt", 0.05)), st["won"], st["lost"], st["none"], st["secs"], st["ours_dead"], st["theirs_dead"],
		st["breaks"], st["our_breaks"], st["rallies"], st["held"], st["why"], st["errors"]]
	if not st["kinds"].is_empty(): line += "  moments %s" % [st["kinds"]]
	if int(st["slot_n"]) > 0: line += "  off-slot %d%%" % roundi(100.0 * st["slot_off"] / st["slot_n"])
	if int(st["duels"]) > 0: line += "  duel winner's side won the battle %d of %d" % [st["duel_then_won"], st["duels"]]
	return line

## The distribution over `runs` fights (percentages and means).
static func stats(o: Dictionary, runs: int, s0: int) -> Dictionary:
	var n := {"ours": 0, "theirs": 0, "none": 0}
	var secs := 0.0
	var od := 0.0
	var td := 0.0
	var br := 0.0
	var obr := 0.0
	var ra := 0.0
	var held := 0
	var why := {}
	var kinds := {}
	var duel_fights: Array = [] # [our champion won, the battle's winner] for every fight with a duel won
	var errors := 0
	var unended := 0
	var slot_n := 0
	var slot_off := 0
	for i in runs:
		var oo := o.duplicate()
		oo["seed"] = s0 + i
		var r := Bench.fight(oo)
		n[r["winner"]] += 1
		secs += float(r["secs"])
		od += r["ours_dead"]
		td += r["theirs_dead"]
		br += r["breaks"]
		obr += r["our_breaks"]
		ra += r["rallies"]
		if r["held_while_broke"]: held += 1
		for w in r["broke_why"]: why[w] = int(why.get(w, 0)) + 1
		for kk in r["kinds"]:
			for want in ["challenge", "refused", "duel_won", "spears_hold", "last_stand", "rear_guard", "rescue"]:
				if String(kk).begins_with(want): kinds[kk] = int(kinds.get(kk, 0)) + int(r["kinds"][kk])
		if r["kinds"].has("duel_won"): duel_fights.append([r["kinds"].has("duel_won:ours"), r["winner"]])
		errors += r["errors"].size()
		if not r["ended"]: unended += 1
		slot_n += int(r["slot_n"])
		slot_off += int(r["slot_off"])
	var k := 100.0 / float(runs)
	return {"won": roundi(n["ours"] * k), "lost": roundi(n["theirs"] * k), "none": roundi(n["none"] * k), "secs": secs / runs,
		"ours_dead": od / runs, "theirs_dead": td / runs, "breaks": br / runs, "our_breaks": obr / runs, "rallies": ra / runs, "held": roundi(held * k),
		"why": why, "errors": errors, "unended": unended, "kinds": kinds,
		"duel_then_won": duel_fights.filter(func(x): return (x[0] and x[1] == "ours") or (not x[0] and x[1] == "theirs")).size(), "duels": duel_fights.size(), "slot_n": slot_n, "slot_off": slot_off}
