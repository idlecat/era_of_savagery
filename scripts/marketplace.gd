## The marketplace (docs/simulation.md §12.7, society.md §14.40): where households buy and sell.
## Every good that changes hands for money is trade: a piece the stores hand out to a
## household that pays for it (society.gd _hand_out), a maker's fee to a workshop, a
## tavern's drink, a piece sold over a stall. trade is measured as turnover, the worth that
## changes hands a day. Once there is enough of it, the planner lays out a market on the
## plaza (rules.json improvements, condition `trade_above`), and as the trade grows the market
## grows with it: stalls, a square, a grand market (structures.json `market`, upgrades in
## rules.json buildings). A market's stalls are workplaces: a maker without a workshop of
## their own works at a free stall by day (society.gd assign_craft), a little faster than at
## home (no time lost hawking door to door), and what they make is sold there and then to the
## household that wants it most and can pay, which pays the maker's family; the market's dues
## go to the commons. Unsold, the piece goes to the stores as from home.
## Owned by the simulation as `sim.mkt`; numbers in config/society.json marketplace.
extends RefCounted

const D = preload("res://scripts/data.gd")
const E = preload("res://scripts/entities.gd")

var MP: Dictionary = preload("res://scripts/config.gd").load_cfg("society")["marketplace"]

var sim
var turnover := 0.0 # the worth that changes hands a day, smoothed over MP.days game days
var today := 0.0 # the worth that has changed hands since the day began
var sold := {} # good -> pieces sold since the day began
var sold_last := {} # good -> pieces sold the day before (for the panel and a game master)
var stall_sales := 0 # pieces sold over a stall since the day began
var stall_sales_last := 0
var _day := -1

func _init(s) -> void:
	sim = s

## Worth `value` changed hands (a sale of `qty` of `good`, if a good). Called wherever money
## pays for something a household gets.
func note(value: float, good := "", qty := 0.0) -> void:
	if value <= 0.0: return
	today += value
	if good != "" and qty > 0.0: sold[good] = float(sold.get(good, 0.0)) + qty

## The day's turnover folded in at each new day.
func update(_dt: float) -> void:
	var d: int = sim.day()
	if d == _day: return
	if _day >= 0:
		var k := 1.0 / maxf(1.0, float(MP["days"]))
		turnover += (today - turnover) * k
		sold_last = sold
		stall_sales_last = stall_sales
	today = 0.0
	sold = {}
	stall_sales = 0
	_day = d

## The worth that changes hands a day (the smoothed turnover, or today's so far if more:
## a busy morning counts before the day is over).
func per_day() -> float:
	var frac: float = clampf(sim.day_frac(), 0.25, 1.0)
	return maxf(turnover, today / frac if _day == sim.day() else 0.0)

## How much trade a day the markets standing can carry (structures.json market.carries, each
## at the stage it stands at: one being grown counts as what it was). The plan prices a market,
## or its growing, by how far the trade has outgrown this (society.gd build_price).
func carried() -> float:
	var c := 0.0
	for s in sim.structures:
		if s.built and sim.ours(s) and is_market(s.type): c += float(D.STRUCTURES[s.type]["market"].get("carries", 0.0))
	return c

## Whether a building of type t is a market (structures.json `market`).
static func is_market(t: String) -> bool:
	return D.STRUCTURES.get(t, {}).has("market")

## How many stalls a market has (its stage's, or the stage it is growing into, once done).
func stalls(s: E.Structure) -> int:
	return int(D.STRUCTURES[s.type]["market"]["stalls"])

## Who works at the market's stalls now.
func vendors(s: E.Structure) -> Array:
	return sim.living().filter(func(u): return u.job.get("type", "") == "craft" and int(u.job.get("struct_id", -1)) == s.id)

## The markets of ours that stand.
func markets() -> Array:
	return sim.our_built().filter(func(s): return is_market(s.type))

## A market in u's settlement with a free stall, by day (the stalls close at night), or null.
func stall_for(u: E.Unit) -> E.Structure:
	if sim.rest_time(): return null
	var at: Vector2 = sim.settlement_of(u.home)
	var best: E.Structure = null
	for s in sim.buildings_of(at):
		if not is_market(s.type) or not s.built: continue
		if vendors(s).size() >= stalls(s): continue
		if best == null or s.pos.distance_to(u.home) < best.pos.distance_to(u.home): best = s
	return best

## A piece of `good` made by u at market s is sold over the stall: to the household that wants
## it most and can pay (society.gd buyer_for), which pays u's family the price it would pay
## the stores; the market's dues go to the commons. True if it sold (the buyer has it), false
## if nobody wanted it or could pay (it goes to the stores).
func sell(u: E.Unit, good: String, s: E.Structure) -> bool:
	var soc = sim.soc
	var cost: float = soc.price_of(good) * soc.keep_now()
	var seller = sim.fam.of(u)
	var buyer: E.Unit = soc.buyer_for(good, cost, seller)
	if buyer == null: return false
	soc.pay_for(buyer, good, cost, seller)
	var dues := cost * clampf(float(D.STRUCTURES[s.type]["market"]["dues"]), 0.0, 1.0) # (a due above the price would make the seller pay the buyer)
	seller.purse += cost - dues
	sim.fam.note_brought(seller, u, cost - dues)
	soc.public_purse += dues
	stall_sales += 1
	return true

## How many shoppers to draw at market s (presentation only: not people of the sim): the
## trade a day over crowd.per each, at most crowd.max of its stage, none at night.
func crowd(s: E.Structure) -> int:
	if not s.built or sim.rest_time(): return 0
	var c: Dictionary = MP["crowd"]
	var most := int(D.STRUCTURES[s.type]["market"].get("crowd", c["max"]))
	return clampi(int(per_day() / maxf(1.0, float(c["per"]))) + (1 if per_day() > 0.0 else 0), 0, most)

## For a game master and the HUD: the turnover, what sold yesterday, and each market's stalls.
func summary() -> Dictionary:
	var list: Array = []
	for s in markets():
		list.append({"id": s.id, "type": s.type, "stalls": stalls(s), "vendors": vendors(s).map(func(v): return v.id), "pos": [s.pos.x, s.pos.y]})
	return {"turnover": turnover, "per_day": per_day(), "today": today, "sold_yesterday": sold_last.duplicate(), "stall_sales_yesterday": stall_sales_last, "markets": list}
