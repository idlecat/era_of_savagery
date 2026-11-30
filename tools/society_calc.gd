## The society model's calculator (docs/society.md §12). For each
## level of config/society.json it solves a periodic year at a fixed size: the 8-day year
## day by day (each season's yields and hunger, the allocation of model §8 with food's two
## windows, the stores carried over and spoiling), repeated until the stores at the start
## of spring come round the same. It prints the year-averaged share of hands per need
## against the model's share table, R, h, the walk, the coverage of every need and the
## standard; per season, the rhythm; and with --sweep, the size at which each level meets
## its ceiling. Nothing here touches the game.
##
## $GODOT --headless --path . --script res://tools/society_calc.gd -- [--level=all|band,camp,...]
##     [--n=N] (another size than the level's own) [--seasons] (the per-season table)
##     [--sweep] (sizes from half to three times the level's: where coverage falls)
##     [--fit] (what the fitted knobs would need to be to land the share table)
##     [--no-institutions] (town and city without the Council and the Code)
##     [--delta=D] [--base=B] (try another horizon discount or food base rate, nothing written)
extends SceneTree

const M = preload("res://scripts/society_model.gd")
const Config = preload("res://scripts/config.gd")

const NEEDS := ["shelter", "warmth", "health", "safety", "order", "knowledge", "comfort", "spirit"]
const COLS := ["food", "shelter_warmth", "health", "safety", "order", "knowledge", "comfort_spirit"]
const SEASONS := ["spring", "summer", "autumn", "winter"]

var S: Dictionary # config/society.json
var RULES: Dictionary
var EVENTS: Dictionary
var args := {}

func _initialize() -> void:
	for s in OS.get_cmdline_user_args():
		var kv := s.trim_prefix("--").split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	S = Config.load_cfg("society")
	RULES = Config.load_cfg("rules")
	EVENTS = Config.load_cfg("events")
	var names: Array = []
	for k in S["levels"]:
		if k != "_doc": names.append(k)
	if args.get("level", "all") != "all": names = names.filter(func(n): return n in str(args["level"]).split(","))
	var fits := {}
	for lv in names:
		var L: Dictionary = S["levels"][lv]
		var n := float(args.get("n", L["N"]))
		var inst = null if not args.has("no-institutions") else false
		var r := solve(L, n, inst)
		report(lv, L, n, r)
		if args.has("seasons"): report_seasons(r)
		if args.has("sweep"): sweep(lv, L, inst)
		if args.has("fit"): fits[lv] = fit(lv, L, n, r)
	if args.has("fit"):
		print("\n== Fitted (paste into config/society.json levels.<level>.hands, then rerun) ==")
		print(JSON.stringify(fits, " "))
	quit(0)

# ------------------------------------------------------------------ the year
## The periodic year for level L at size n; inst overrides the level's institutions. The day
## is society_model.gd's day_step (the game's rival clans step the same day).
func solve(L: Dictionary, n: float, inst = null) -> Dictionary:
	var opt := {"meal": _meal_add(["fire"])} # (every level cooks at the fire)
	if args.has("base"): opt["base"] = float(args["base"])
	if args.has("delta"): opt["delta"] = float(args["delta"])
	var K := M.day_consts(S, RULES, EVENTS, L, n, inst, opt)
	var days := int(K["days"])
	var st := {"stores": 0.0, "food_hands": float(K["workers"]) * 0.5, "days_ahead": float(S["horizon_max"])}
	var spring_prev := -1.0
	var rec: Array = []
	var years := 0
	var year_food := 1.0
	for y in 60:
		years = y + 1
		rec = []
		var spring := float(st["stores"])
		for t in days: rec.append(M.day_step(K, st, t))
		year_food = 0.0
		for d in rec: year_food += d["eaten"]
		if spring_prev >= 0.0 and absf(spring - spring_prev) < 0.005 * year_food: break
		spring_prev = spring
	return {"rec": rec, "workers": K["workers"], "n": n, "kids": K["kids"], "adults": K["adults"], "walk": K["walk"], "h_food": K["h_food"], "D": K["D"], "days": days, "years": years,
		"t_share": K["t_share"], "products": K["products"], "year_food": year_food, "institutions": K["institutions"]}

## What the methods `ids` add to a meal's fill (their `meal` effects, config/techs.json).
func _meal_add(ids: Array) -> float:
	var a := 0.0
	for t in Config.load_cfg("techs")["list"]:
		if not str(t["id"]) in ids: continue
		for e in t.get("effects", []):
			if e.get("stat", "") == "meal": a += float(e.get("add", 0.0))
	return a

# ------------------------------------------------------------------ reading the year
func _shares(r: Dictionary, which := -1) -> Dictionary:
	var out := {}
	for c in COLS: out[c] = 0.0
	out["idle"] = 0.0
	var nd := 0
	for d in r["rec"]:
		if which >= 0 and d["si"] != which: continue
		nd += 1
		out["food"] += d["food_hands"]
		out["shelter_warmth"] += d["need"]["shelter"] + d["need"]["warmth"]
		out["comfort_spirit"] += d["need"]["comfort"] + d["need"]["spirit"]
		for k in ["health", "safety", "order", "knowledge"]: out[k] += d["need"][k]
		out["idle"] += d["idle"]
	for k in out: out[k] /= maxf(1.0, nd) * r["workers"]
	return out

func _stats(r: Dictionary) -> Dictionary:
	var own := 0.0
	var fhd := 0.0
	var eaten := 0.0
	var own_a := 0.0
	var fhd_a := 0.0
	var eat_a := 0.0
	var cov := {}
	for need in NEEDS: cov[need] = 0.0
	var c_now_min := 1.0
	var stores_max := 0.0
	var intake := 0.0
	var prev = null
	for d in r["rec"]:
		own += d["own"]
		fhd += d["food_hands"]
		eaten += d["eaten"]
		if d["si"] <= 1:
			own_a += d["own"]
			fhd_a += d["food_hands"]
			eat_a += d["eaten"]
		for need in NEEDS: cov[need] += d["cov"][need]
		c_now_min = minf(c_now_min, d["c_now"])
		stores_max = maxf(stores_max, d["stores"])
		if prev != null:
			intake = maxf(intake, d["food_hands"] - prev["food_hands"])
			for need in NEEDS: intake = maxf(intake, d["need"][need] - prev["need"][need])
		prev = d
	var nd: int = r["rec"].size()
	for need in NEEDS: cov[need] /= nd
	var w: float = r["workers"]
	# R = food a food hand makes a day over what a worker and their dependants eat a day
	var r_year := (own / maxf(1e-6, fhd)) / (eaten / (w * nd))
	var r_act := (own_a / maxf(1e-6, fhd_a)) / (eat_a / (w * 2.0 * (nd / 4.0)))
	var std := 0.0
	for need in ["shelter", "warmth", "comfort", "spirit"]: std += cov[need]
	std = (std + 1.0) / 5.0 # (food: the year's C_now is 1 unless the stores ran out, below)
	if c_now_min < 1.0: std -= (1.0 - c_now_min) / 5.0
	var d_mouths: float = (r["adults"] + float(S["people"]["child_eats"]) * r["kids"]) / w
	return {"R": r_year, "R_active": r_act, "cov": cov, "c_now_min": c_now_min, "stores_max": stores_max, "intake": intake / w, "standard": std, "d": d_mouths,
		"c": eaten / nd / (r["adults"] + float(S["people"]["child_eats"]) * r["kids"]),
		"tools_share": r["t_share"] / (1.0 + r["t_share"]),
		"payback": M.payback(float(r["products"]) - 1.0 - r["t_share"], r["t_share"]) if r["t_share"] > 0.0 else 0.0}

func report(lv: String, L: Dictionary, n: float, r: Dictionary) -> void:
	var st := _stats(r)
	var sh := _shares(r)
	var T: Dictionary = S["targets"].get(lv, {})
	print("\n== %s, %d people (%d workers, d %.2f), %d years to settle%s ==" % [lv, int(n), int(r["workers"]), st["d"], r["years"], "" if r["institutions"] else ", no institutions"])
	var budget := M.factor_product(L["factors"])
	print("  R %.2f over the year (band %s), %.2f in spring and summer; food share %.0f%% (1/R %.0f%%); c %.2f food a day; walk %.0f%% of a food hand's work (h %.0f s)" %
		[st["R"], str(T.get("R", "?")), st["R_active"], sh["food"] * 100.0, 100.0 / st["R"], st["c"], r["walk"] * 100.0, r["h_food"]])
	print("  productivity factors x%.2f; toolmakers %.1f%% of food hands, payback %.1f" % [budget, st["tools_share"] * 100.0, st["payback"]])
	var line := "  %-15s" % "share"
	for c in COLS: line += " %14s" % c
	print(line + " %8s" % "idle")
	line = "  %-15s" % "model"
	for c in COLS: line += " %13.0f%%" % (sh[c] * 100.0)
	print(line + " %7.0f%%" % (sh["idle"] * 100.0))
	if not T.is_empty():
		line = "  %-15s" % "target"
		for c in COLS: line += " %13.0f%%" % (float(T[c]) * 100.0)
		print(line)
	line = "  %-15s" % "coverage"
	for need in NEEDS: line += " %s %.2f" % [need, st["cov"][need]]
	print(line)
	print("  food: C_now lowest %.2f; the stores peak at %.0f (%.1f days of eating); standard %.2f; the largest one-day intake on a need %.0f%% of the hands" %
		[st["c_now_min"], st["stores_max"], st["stores_max"] / (r["year_food"] / r["days"]), st["standard"], st["intake"] * 100.0])

func report_seasons(r: Dictionary) -> void:
	print("  per season:")
	for si in 4:
		var sh := _shares(r, si)
		var cn := 1.0
		var ch := 0.0
		var nd := 0
		for d in r["rec"]:
			if d["si"] != si: continue
			cn = minf(cn, d["c_now"])
			ch += d["c_h"]
			nd += 1
		var line := "    %-8s" % SEASONS[si]
		for c in COLS: line += " %s %.0f%%" % [c, sh[c] * 100.0]
		print(line + " idle %.0f%%  C_now %.2f C_horizon %.2f" % [sh["idle"] * 100.0, cn, ch / maxf(1, nd)])

func sweep(lv: String, L: Dictionary, inst) -> void:
	var n0 := float(L["N"])
	print("  sweep (the level's methods at other sizes):")
	var ceiling := -1.0
	for m in [0.5, 0.75, 1.0, 1.25, 1.5, 2.0, 2.5, 3.0]:
		var r := solve(L, n0 * m, inst)
		var st := _stats(r)
		var sh := _shares(r)
		var low := ""
		var lowc := 2.0
		for need in NEEDS:
			if st["cov"][need] < lowc:
				lowc = st["cov"][need]
				low = need
		print("    %5d people: R %.2f, food %.0f%%, order %.0f%%, health %.0f%%, comfort+spirit %.0f%%, idle %.0f%%, standard %.2f, lowest %s %.2f, C_now min %.2f" %
			[int(n0 * m), st["R"], sh["food"] * 100.0, sh["order"] * 100.0, sh["health"] * 100.0, sh["comfort_spirit"] * 100.0, sh["idle"] * 100.0, st["standard"], low, lowc, st["c_now_min"]])
		if ceiling < 0.0 and (lowc < float(S["c_floor"]) or st["c_now_min"] < float(S["c_floor"])): ceiling = n0 * m
	print("    ceiling: %s" % ("none below %d" % int(n0 * 3.0) if ceiling < 0.0 else "about %d people (a need's coverage under its floor %.1f)" % [int(ceiling), float(S["c_floor"])]))

## What the level's hands per head would need to be to land its target shares, given the
## food share the year actually gave (model §12's fitted knobs).
func fit(lv: String, L: Dictionary, n: float, r: Dictionary) -> Dictionary:
	var T: Dictionary = S["targets"][lv]
	var sh := _shares(r)
	var w: float = r["workers"]
	var out := {}
	var hands: Dictionary = L["hands"]
	for need in ["health", "safety", "order", "knowledge"]:
		var want := float(T[need]) * w
		var have: float = r["D"][need]
		out[need] = snappedf(float(hands[need]) * (want / have if have > 0.0 else 1.0), 0.0001)
	var sw := float(T["shelter_warmth"]) * w / n
	out["shelter"] = snappedf(sw / 2.0, 0.0001)
	out["warmth"] = snappedf(sw / 2.0, 0.0001)
	var others := 0.0
	for c in ["shelter_warmth", "health", "safety", "order", "knowledge"]: others += float(T[c])
	var cs := maxf(0.0, 1.0 - sh["food"] - others) * w / n # (comfort and spirit take what food and the rest leave)
	out["comfort"] = snappedf(cs * 0.6, 0.0001)
	out["spirit"] = snappedf(cs * 0.4, 0.0001)
	var st := _stats(r)
	var mid := (float(T["R"][0]) + float(T["R"][1])) / 2.0
	print("  fit: comfort+spirit would take %.0f%% (target %.0f%%) after food's %.0f%%; R %.2f against the band's middle %.2f (food base x%.2f would land it)" %
		[cs * n / w * 100.0, float(T["comfort_spirit"]) * 100.0, sh["food"] * 100.0, st["R"], mid, mid / st["R"]])
	return out
