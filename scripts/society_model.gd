## The society model's pure formulas (docs/society.md): one place for the arithmetic the
## calculator (tools/society_calc.gd) and, later, the game's sim.soc both use, so the two
## can't drift apart. Static, no state, no RNG.
extends RefCounted

## Benefit of coverage c: concave, 0 at 0, 1 at 1 and above (model §4).
static func benefit(c: float) -> float:
	if c >= 1.0: return 1.0
	if c <= 0.0: return 0.0
	return 1.0 - (1.0 - c) * (1.0 - c)

## The actual rise in benefit from adding supply s to a need of demand d at coverage c
## (model §8): bounded by 1 - B(c), and 0 once c >= 1 or with nothing to add.
## The days of eating food's today window keeps in store for `n` people: `reserve_days` at a
## band's size `reserve_n`, less as the people grow, by sqrt(reserve_n / n): the reserve guards
## against a day's chance (a hunt that fails, a meal and a birth on a lean day), and a day's
## intake from many hands varies less, as a sum of many draws does (docs/simulation.md §9.1).
static func reserve_days(work: Dictionary, n: float) -> float:
	var r := float(work["reserve_days"])
	var n0 := float(work.get("reserve_n", 0.0))
	return r * minf(1.0, sqrt(n0 / n)) if n0 > 0.0 and n > 0.0 else r

static func gain(c: float, s: float, d: float) -> float:
	if d <= 0.0 or s <= 0.0 or c >= 1.0: return 0.0
	return benefit(minf(1.0, c + s / d)) - benefit(c)

## Demand that grows faster than people (model §6): a × x × (x / x0)^k.
static func scaled(a: float, x: float, x0: float, k: float) -> float:
	if x <= 0.0: return 0.0
	return a * x * pow(x / maxf(1e-6, x0), k)

## Order's demand (model §6): coordination a_c × n once a Steward exists, plus disputes
## a_d × max(0, n - n0) × (n / n0)^k past the face-to-face limit. In units of order-work a
## day at an informal keeper's full span.
static func order_demand(n: float, a_c: float, a_d: float, n0: float, k: float, steward: bool) -> float:
	var coord := a_c * n if steward else 0.0
	var disputes := a_d * maxf(0.0, n - n0) * pow(maxf(n, 1.0) / n0, k)
	return coord + disputes

## A keeper's span (model §6): an informal keeper's shrinks past n1 (n1 / n); an
## institution's doesn't, and the Code multiplies it.
static func order_span(n: float, n1: float, institutions: bool, code_mult: float) -> float:
	if institutions: return code_mult
	return 1.0 if n <= n1 else n1 / n

## Food a day for one person (model §2): the hunger of a day at rest plus the walk's,
## filled `fill` hunger per `meal` food. hunger_day already carries the season.
static func food_per_day(hunger_day: float, walk_paces: float, walk_hunger: float, meal: float, fill: float) -> float:
	return (hunger_day + walk_paces * walk_hunger) * meal / maxf(1e-6, fill)

## The share of hands food takes at a given R (model §3.2): (1 + m) / R.
static func food_share(r: float, m: float) -> float:
	return (1.0 + m) / maxf(1e-6, r)

## Output of n hands on a land-limited source (model §3.2): f a day each, at most y a day
## in all, with diminishing returns: y × (1 - e^(-n f / y)). y <= 0 = no land limit.
static func land_output(n: float, f: float, y: float) -> float:
	if n <= 0.0 or f <= 0.0: return 0.0
	if y <= 0.0: return n * f
	return y * (1.0 - exp(-n * f / y))

## What one more hand adds on that source (the derivative, model §3.2).
static func land_marginal(n: float, f: float, y: float) -> float:
	if f <= 0.0: return 0.0
	if y <= 0.0: return f
	return f * exp(-n * f / y)

## A trade's payback (model §8): hands freed elsewhere per hand it takes.
static func payback(freed: float, taken: float) -> float:
	return freed / taken if taken > 0.0 else 0.0

## The product of the productivity factors (model §3: the budget).
static func factor_product(f: Dictionary) -> float:
	var p := 1.0
	for k in f: p *= float(f[k])
	return p

# ------------------------------------------------------------------ the day's allocation (model §8)
# The periodic year of tools/society_calc.gd, a day at a time, so the calculator and an
# aggregate society (a rival clan, vision_plan phase 3) step the same arithmetic.

const NEEDS := ["shelter", "warmth", "health", "safety", "order", "knowledge", "comfort", "spirit"]

## A need's value per person (model §8): each channel's value times how much of it the need
## moves when uncovered (society.json impact).
static func value_of(S: Dictionary, need: String) -> float:
	var v := 0.0
	var imp: Dictionary = S["impact"][need]
	for ch in imp: v += float(S["values"][ch]) * float(imp[ch])
	return v

## What a day at level L and size n is made of: the people, the working time, a hand's food a
## day on each source in each season, the other needs' demand in hands and their values. The
## constants of day_step(). `inst` overrides the level's institutions; `opt` may hold `base`
## (the food rate), `delta` (the horizon's discount), `method` (multiplies the level's method
## factor: the methods a clan knows), `order_span` (multiplies the keepers' span) and `meal`
## (what the methods known add to a meal's fill: fire's cooking, config/techs.json).
static func day_consts(S: Dictionary, RULES: Dictionary, EVENTS: Dictionary, L: Dictionary, n: float, inst = null, opt: Dictionary = {}) -> Dictionary:
	var P: Dictionary = S["people"]
	var kids := n * float(P["children"])
	var adults := n - kids
	var workers := adults * (1.0 - float(P["unwell"]))
	var dps := int(EVENTS["seasons"]["days"])
	var h_work := float(S["day"]["awake"]) - float(S["day"]["meals_life"])
	var walk := clampf(float(L["walk"]) * sqrt(n / float(L["N"])), 0.02, float(S["walk"]["cap"]))
	var h_food := h_work * (1.0 - walk)
	var sv: Dictionary = RULES["survival"]
	var speed := float(S["walk"]["speed"])
	var F: Dictionary = L["factors"]
	var non_method := float(F["products"]) * float(F["skill"]) * float(F["techniques"]) * float(F["culture"])
	var tools: Dictionary = S["tools"]
	var t_share := 0.0 if float(F["products"]) <= 1.0 else 1.0 / (float(tools["wear_days"]) * float(tools["make_per_day"])) # (toolmakers per food hand)
	var srcs: Array = L["sources"]
	var rate := {}
	for src in srcs:
		var sd: Dictionary = S["food"]["sources"][src]
		rate[src] = []
		for si in 4:
			var f := float(opt.get("base", S["food"]["base"])) * (float(F["method"]) * float(opt.get("method", 1.0)) if sd["method"] else 1.0) * non_method * float(sd["rel"]) * float(sd["season"][si]) * h_food
			rate[src].append(f / (1.0 + t_share))
	var hands: Dictionary = L["hands"]
	var institutions: bool = L["institutions"] if inst == null else bool(inst)
	var dem := {}
	for need in NEEDS:
		match need:
			"health": dem[need] = float(hands["health"]) * n * pow(n / float(S["health"]["n_ref"]), float(S["health"]["density_k"]))
			"safety": dem[need] = maxf(float(S["safety"]["vigilance"]), float(hands["safety"]) * pow(n / float(S["safety"]["n_ref"]), float(S["safety"]["wealth_k"]))) * n
			"order":
				var o: Dictionary = S["order"]
				dem[need] = float(hands["order"]) * order_demand(n, float(o["a_c"]), float(o["a_d"]), float(o["n0"]), float(o["k"]), L["steward"]) / (order_span(n, float(o["n1"]), institutions, float(o["code_mult"])) * float(opt.get("order_span", 1.0)))
			_: dem[need] = float(hands[need]) * n
	var V := {}
	for need in NEEDS: V[need] = value_of(S, need)
	return {"S": S, "L": L, "n": n, "kids": kids, "adults": adults, "workers": workers, "dps": dps, "days": dps * 4, "walk": walk, "h_food": h_food,
		"paces_food": h_work * walk * speed, "paces_in": h_work * float(S["walk"]["indoor"]) * speed, "fill": float(sv["meal_fill"]) + float(opt.get("meal", 0.0)), "sv": sv,
		"hunger_s": EVENTS["seasons"]["hunger"], "rate": rate, "srcs": srcs, "t_share": t_share, "products": float(F["products"]), "D": dem, "V": V,
		"v_now": value_of(S, "food_now"), "institutions": institutions, "harvest": harvest_season(S, srcs), "delta": float(opt.get("delta", S["delta"])),
		"step": maxf(0.25, workers / 400.0)} # (a quarter of a working day: small tribes split their days)

## Food eaten a day in season si with fh hands on food (their walk makes them hungrier).
static func day_demand(K: Dictionary, si: int, fh: float) -> float:
	var sv: Dictionary = K["sv"]
	var hd := float(sv["hunger_rate"]) * 90.0 * float(K["hunger_s"][si])
	return float(sv["meal"]) / float(K["fill"]) * (hd * (float(K["adults"]) + float(K["S"]["people"]["child_eats"]) * float(K["kids"])) + fh * float(K["paces_food"]) * float(sv["walk_hunger"]) + (float(K["workers"]) - fh) * float(K["paces_in"]) * float(sv["walk_hunger"]))

## Food one more q hands add on src in season si (land-limited, model §3.2).
static func added(K: Dictionary, src: String, have: float, q: float, si: int) -> float:
	var f: float = K["rate"][src][si]
	if f <= 0.0: return 0.0
	var sd: Dictionary = K["S"]["food"]["sources"][src]
	var y := float(K["L"]["Y"].get(src, 0)) * float(sd["season"][si])
	return land_output(have + q, f, y) - land_output(have, f, y)

## Food's look-ahead coverage (model §4): the lowest running coverage over the horizon,
## (the stores, spoiling, plus the supply so far) / (the demand so far), at its worst day;
## returns [coverage, the worst day's index]. `add` is a candidate hand's supply by day.
static func c_horizon(stores: float, keep: float, sup: Array, dem: Array, add: Array) -> Array:
	var have := 0.0
	var need := 0.0
	var worst := INF
	var at := 0
	for j in dem.size():
		have += float(sup[j]) + float(add[j])
		need += float(dem[j])
		var r := (stores * pow(keep, j + 1) + have) / maxf(1e-6, need)
		if r < worst:
			worst = r
			at = j
	return [worst, at]

## The harvest window: the last season in which the fields and the wild yield before one in
## which they don't (model §4).
static func harvest_season(S: Dictionary, srcs: Array) -> int:
	for si in 4:
		var now := 0.0
		var nxt := 0.0
		for src in ["wild", "field"]:
			if not src in srcs: continue
			now += float(S["food"]["sources"][src]["season"][si])
			nxt += float(S["food"]["sources"][src]["season"][(si + 1) % 4])
		if now > 0.0 and nxt <= 0.0: return si
	return 2

## Days in the horizon from day t: through the next lean season, to its end (the day after
## the season that follows the harvest window), clamped to horizon_max (model §4).
static func horizon_days(S: Dictionary, t: int, dps: int, days: int, harvest: int) -> int:
	var end := ((harvest + 2) % 4) * dps # (the first day after the lean season)
	if end <= t: end += days
	return clampi(end - t, 1, int(S["horizon_max"]))

## One day t of the year (0 .. days-1): every working hand placed where its weight is greatest
## (model §8: food's two windows, today and the horizon; the other needs by coverage), the
## stores carried over and spoiling. `st` carries the state from day to day: stores,
## food_hands (yesterday's), days_ahead (the horizon's worst day). Returns the day's record:
## hands by source and by need, idle, food made and eaten, the stores, coverage.
static func day_step(K: Dictionary, st: Dictionary, t: int) -> Dictionary:
	var S: Dictionary = K["S"]
	var L: Dictionary = K["L"]
	var n := float(K["n"])
	var dps := int(K["dps"])
	var days := int(K["days"])
	var srcs: Array = K["srcs"]
	var vals: Dictionary = S["values"]
	var imp_h: Dictionary = S["impact"]["food_horizon"]
	var stores := float(st.get("stores", 0.0))
	var food_hands_prev := float(st.get("food_hands", float(K["workers"]) * 0.5))
	var days_ahead_prev := float(st.get("days_ahead", float(S["horizon_max"])))
	var si := int(t / dps) % 4
	var d_today := day_demand(K, si, food_hands_prev)
	var hz := horizon_days(S, t, dps, days, int(K["harvest"]))
	var keep := 1.0 - float(L["spoil"])
	var imp := float(L["import"])
	var h_seasons: Array = []
	var dem: Array = []
	var sup: Array = []
	for j in hz:
		var sj := int(((t + j) % days) / dps)
		h_seasons.append(sj)
		dem.append(day_demand(K, sj, food_hands_prev))
		sup.append(imp * dem[j])
	var s_today := imp * d_today
	var nsrc := {}
	for src in srcs: nsrc[src] = 0.0
	var nneed := {}
	for need in NEEDS: nneed[need] = 0.0
	var left := float(K["workers"])
	var v_h := float(vals["growth"]) * float(imp_h.get("growth", 0.0)) + float(vals["mortality"]) * float(imp_h.get("mortality", 0.0)) * pow(float(K["delta"]), days_ahead_prev)
	var zero: Array = []
	for j in hz: zero.append(0.0)
	var D: Dictionary = K["D"]
	var V: Dictionary = K["V"]
	var step := float(K["step"])
	while left > 0.0:
		var q := minf(step, left)
		var best := ""
		var bw := 1e-9
		var c_now := (stores + s_today) / (d_today * (1.0 + reserve_days(S["work"], n))) # (today's eating and a reserve in store, as the game's Steward: society.gd)
		var c_h: float = c_horizon(stores, keep, sup, dem, zero)[0]
		for src in srcs:
			var s_now := added(K, src, nsrc[src], q, si)
			if s_now <= 0.0: continue # (no delayed payoff: work that yields nothing today is credited nothing)
			var add: Array = []
			for sj in h_seasons: add.append(added(K, src, nsrc[src], q, sj))
			var c_h2: float = c_horizon(stores, keep, sup, dem, add)[0]
			var w := n * (float(K["v_now"]) * gain(c_now, s_now, d_today) + v_h * (benefit(c_h2) - benefit(c_h)))
			if w > bw:
				bw = w
				best = "food:" + src
		for need in NEEDS:
			var w2: float = float(V[need]) * n * gain(nneed[need] / maxf(1e-6, D[need]), q, D[need])
			if w2 > bw:
				bw = w2
				best = need
		if best == "": break # (every need covered: the rest is leisure)
		if best.begins_with("food:"):
			var src2 := best.trim_prefix("food:")
			s_today += added(K, src2, nsrc[src2], q, si)
			for jj in hz: sup[jj] += added(K, src2, nsrc[src2], q, h_seasons[jj])
			nsrc[src2] += q
		else: nneed[best] += q
		left -= q
	var fh := 0.0
	for src in srcs: fh += nsrc[src]
	var eaten: float = day_demand(K, si, fh)
	var c_now_day := minf(1.0, (stores + s_today) / eaten)
	var hr: Array = c_horizon(stores, keep, sup, dem, zero)
	var c_h_day: float = hr[0]
	st["food_hands"] = fh
	st["days_ahead"] = float(hr[1]) if c_h_day < 1.0 else float(hz) # (the horizon's discount runs to the worst day)
	var short := maxf(0.0, eaten - (stores + s_today)) # (what the stores and the day's food could not feed)
	stores = maxf(0.0, stores + s_today - eaten)
	var safe := float(S["spoil_free"]["food"])
	if stores > safe: stores = safe + (stores - safe) * keep # (the first 30 keep, as in the game)
	st["stores"] = stores
	var cov := {}
	for need in NEEDS: cov[need] = 1.0 if D[need] <= 1e-6 else minf(1.0, nneed[need] / D[need]) # (no demand: covered)
	return {"si": si, "src": nsrc.duplicate(), "need": nneed.duplicate(), "idle": left, "food_hands": fh, "tools": fh * float(K["t_share"]) / (1.0 + float(K["t_share"])),
		"own": s_today - imp * d_today, "made": s_today, "eaten": eaten, "short": short, "stores": stores, "c_now": c_now_day, "c_h": c_h_day, "cov": cov, "hz": hz, "worst": hr[1]}
