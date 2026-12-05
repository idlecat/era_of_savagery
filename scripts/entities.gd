## Plain data classes for simulated entities.
extends RefCounted

class Unit:
	var id: int
	var name: String
	var epithet: String
	var traits: Array = []
	var color: Color
	var pos: Vector2
	var home: Vector2
	var max_hp: float
	var hp: float
	var hunger: float = 80.0
	var atk: float
	var def: float
	var spd: float
	var skills: Dictionary = {} # skill -> {"lv": int, "xp": float}
	var arms: Dictionary = {} # weapon -> {"lv": int, "xp": float}: mastery (arms.gd)
	var knack: Dictionary = {} # weapon -> talent for it, fixed from birth (1.0 = ordinary)
	var wield: String = "" # the weapon they are told to carry ("" = their own choice)
	var memory: Array = [] # [{day, text, impact, t}]
	## The people whose job or role was replaced since society.gd last counted who is at
	## what (sim.jobs_changed(u) adds someone whose job was edited in place): it counts again
	## only them. Static, not saved; past DIRTY_MAX it is dropped and `overflow` set, and the
	## next count is made afresh (a game that asks for no count keeps no list).
	static var dirty: Array = []
	static var overflow := false
	const DIRTY_MAX := 4096
	static func touched(u) -> void:
		if overflow: return
		if dirty.size() >= DIRTY_MAX:
			dirty.clear()
			overflow = true
			return
		dirty.append(u)
	## The step of game time their last update covered (the tick, or several for someone out of
	## danger: rules.json lod): the drawing glides them to where it took them over as long
	## (world_view.gd glide). Not saved: a _cache.
	var _cache_dt := 0.05
	var job: Dictionary = {}: # empty = idle
		set(v):
			job = v
			touched(self)
	var job_key: String = ""
	var path: Array = [] # Array[Vector2]
	var detour: Array = [] # the way round a wall to path[0] (walls.leg)
	var detour_to: Vector2 = Vector2(-1e9, -1e9) # the waypoint the detour was found for
	var detour_t: float = -1e9 # when it was found
	var siege_id: int = -1 # the wall piece that shuts them out (walls.at_wall), -1 none
	var wall_wait: float = 0.0 # how long they have stood at a wall with no way through
	var wall_cd: float = 0.0 # a raider's next blow at a wall
	var dest: Variant = null
	var carry_type: String = ""
	var carry_amt: int = 0
	var gather_t: float = 0.0
	var cd: float = 0.0
	var role: String = "": # "", "contract"
		set(v):
			role = v
			touched(self)
	var contract_id: int = -1
	var title: String = ""
	var battles: int = 0 # battles fought (battle.gd: the command score)
	var last_hit_t: float = -99.0
	var attacker_id: int = -1
	var dead: bool = false
	var act: String = "Idle" # shown to the player (translated by I.act()); never compare it in logic
	var doing: String = "" # what the hands are busy with right now (chop, build, fight, ritual, dance...): logic, poses and sounds read this; update_unit clears it each tick
	var play: String = "" # a child's game (folk.play): chase, hunters, watch
	var xp_acc: float = 0.0
	var xp_flush_t: float = 0.0
	var wander_t: float = 0.0
	var wander_to: Variant = null
	var idle_t: float = 0.0
	var job_t: float = 0.0 # when the current job was given (night orders keep people up)
	var sleeping: bool = false
	var bed_id: int = -1 # the hut someone sleeps in tonight (-1 = by a fire or in the open)
	var home_id: int = -1 # the home they live in, kept by day: the one their household owns, else the hut they last slept in (households stage 3)
	var inside: int = -1 # the building someone works indoors in (a craft at home), -1 outside
	var bed_pos: Variant = null
	var fell_t: float = 0.0 # when they died
	var buried: bool = false
	var death_cause: String = "" # how they fell (already translated)
	var carrier_id: int = -1 # who is carrying the body to the burial ground
	var carry_kind: String = "" # node kind of the load being carried (mushroom, honey...)
	var herb_t: float = -1.0 # willow-bark tea working until
	var tended_t: float = -1.0 # a healer at the heal job tends them until (society.gd)
	var salve_t: float = -1.0 # yarrow poultice working until
	var walked: float = 0.0 # distance walked since the last meal tick (walking makes people hungry)
	var born_t: float = -9999.0 # (children)
	var parent_id: int = -1
	var spouse_id: int = -1 # who they married (families.gd marry(); married while the spouse lives: fam.spouse_of())
	var watch_id: int = -1 # the grown-up a child is watching
	var ox: bool = false # leads one of the tribe's pack oxen while gathering (+50% load)
	var kills: int = 0
	var deeds: Dictionary = {} # deed -> count: the record rank trials are checked against (ranks.gd)
	var mentors: Dictionary = {} # skill -> ids of the leaders they worked under (ranks.learned_under)
	var career: String = "" # the trade they live by (careers.gd; "" = none, they do whatever is asked)
	var work_reason: Dictionary = {} # last society allocation: priced alternatives and why this work won (saved for the person sheet)
	var calling: Dictionary = {} # career id -> points from the work they have done (careers.gd)
	var family_id: int = -1 # the family they belong to (families.gd: it owns the purse, the goods and the homes); -1 until founded
	var resume_job: Dictionary = {}
	var resume_key: String = ""
	var resume_t: float = 0.0
	var hero: bool = false
	var sick: float = 0.0 # 1 = just fell ill, 0 = healthy
	var immune_t: float = 0.0
	# everyday life (life.gd, config/life.json); each person stands for one family line
	var morale: float = 60.0 # spirits, 0..100
	var fatigue: float = 0.0 # weariness, 0..100 (sleep clears it)
	var bonds: Dictionary = {} # other person's id -> -100..100 (friends above, rivals below)
	var talk_with: int = -1 # who they are talking with as they go about the day (-1 none; life.gd conversations)
	var talk_until: float = 0.0 # when that conversation ends
	var company: int = 0 # friends (+) or rivals (-) working nearby, this second
	var grief: float = 0.0
	var mourn_id: int = -1 # whose grave they visit
	var cheer: float = 0.0 # lift from their own deeds, fading
	var low_t: float = 0.0 # seconds in despair (the family may want to leave)
	var meal_slot: int = -1 # the last meal time they were called to (day * 10 + meal)
	var wake_until: float = -1.0
	var face: Variant = null # where they look while standing (the fire, the one they talk to)
	var say: String = "" # a speech mark over their head (already translated)
	var say_kind: String = "" # the situation it came from (life.gd "talk"): picks the bubble icon
	var say_until: float = -1.0
	var say_t: float = 0.0 # when they may speak again
	var gone: bool = false # left the tribe (also dead + buried: out of every count)

	func lv(skill: String) -> int:
		return skills[skill]["lv"]

	func has_trait(t: String) -> bool:
		return traits.has(t)

## A family (docs/families.md): what owns, inherits and is remembered. A person is the agent
## that walks, works and fights; their family holds the purse, the goods and the homes
## (E.Structure.household is a family's id). An ended family stays in families.list.
class Family:
	var id: int # the founder's id (no other family can have it), or a fresh sim id
	var name: String = "" # the founder's name (an id, shown via tr())
	var founder_id: int = -1
	var head_id: int = -1 # who speaks for it now
	var members: Array = [] # ids of everyone who has belonged to it, in the order they joined (who still does and lives: families.living_members())
	var purse: float = 0.0 # what it has kept of its members' work (society.gd, households stage 2: a claim on the commons)
	var goods: Dictionary = {} # good id -> how much of it the family owns (tools, cloth, pots; worn by its members' use: households stage 4)
	var brought: Dictionary = {} # member id -> what they brought into the purse, less what was spent on them alone (the ledger: docs/families.md §4.5)
	var origin: String = "founder" # "founder", "born", "newcomer", "clan:<id>"
	var parent_family: int = -1 # the family it split from (-1 none)
	var founded_t: float = 0.0
	var ended_t: float = -1.0 # when its last member died or left (-1: it lives)
	var end_cause: String = "" # "died out", "left", "merged" (its last member taken into another family) ("" while it lives)
	var history: Array = [] # [{t, what, ...}] short records: "head" (who), "inherited" (from), "ended", "split", "founded", "joined", "married" (who, to, with)
	var color: Color = Color(0, 0, 0, 0) # the family's colour: its members' clothes and the cloth by its door (unset: transparent; families.colour_of())
	var ties: Dictionary = {} # other family id -> alliance, -100..100 (made by marriages, a game master; worn by quarrels; families.gd)

class Predator:
	var id: int
	var spotted: bool = false # a lookout tower has called it out
	var name: String = "saber-toothed tiger"
	var pos: Vector2
	var hp: float = 70.0
	var max_hp: float = 70.0
	var atk: float = 8.0
	var def: float = 3.0
	var spd: float = 70.0
	var cd: float = 0.0
	var path: Array = []
	var detour: Array = [] # the way round a wall to path[0] (walls.leg)
	var detour_to: Vector2 = Vector2(-1e9, -1e9) # the waypoint the detour was found for
	var detour_t: float = -1e9 # when it was found
	var siege_id: int = -1 # the wall piece that shuts them out (walls.at_wall), -1 none
	var wall_wait: float = 0.0 # how long they have stood at a wall with no way through
	var wall_cd: float = 0.0 # a raider's next blow at a wall
	var goal: Variant = null
	var dead: bool = false
	var fled: bool = false
	var fleeing: bool = false
	var prowl_t: float = 0.0
	var den: Variant = null # home lair (prowls around it)
	var kind: String = "tiger" # "tiger", "wolf", "warrior" (rival war band) or "hunter" (rival, peaceful)
	var clan: String = "" # rival clan id for warriors and hunters
	var loot: bool = false # a raider carrying stolen food home
	var homeward: bool = false # a clan member routing back to its village
	var guard: bool = false # defending its own village against our war party
	var arrived: bool = false # a trader who has reached our village
	var raid: bool = false # a den tiger out hunting in the village
	var raid_t: float = 0.0
	var aim_id: int = -1 # a raider's target: a building of ours outside the wall (-1: the village itself)
	var blow_secs: float = 1.25 # seconds between a clan warrior's blows in a battle (battle.json clan_cd at its making)
	var weapon: String = "club" # a clan warrior's weapon (config/weapons.json id; battle.json clan_weapons by its clan's era)
	var leader: bool = false # its war band's leader (battle.gd: the side's commander)
	var hit_t: float = -100.0 # sim time it was last struck (battle.gd: a struck warrior fights)
	var band_id: int = -1 # the war band (warfare.gd) that moves it while the band musters, scouts or waits; -1: on its own
	var scout: bool = false # the band's scout, out to look at us
	var carry: float = 0.0 # the food a raider carries off (taken back if it falls)
	var prey_id: int = -1 # the person it is going for (-1: nobody)
	var struck_t: float = -100.0 # sim time of its last blow (hunt.gd: a band waits less while it mauls someone)
	var stalk_id: int = -1 # a stalker's quarry (hunt.gd stalk: a saber-tooth creeping up on someone alone), -1 none
	var pounced: bool = false # it has sprung on its quarry and is mauling them
	var ambush: bool = false # its first blow after the spring is still to land (x pounce_mult)
	var rest_t: float = 0.0 # seconds left slinking off after giving up on a quarry (it hunts nobody meanwhile)
	var look_t: float = 0.0 # seconds until it looks round for someone alone again

class ResNode:
	## Bumped when a food node changes its kind in place (a deer killed becomes a carcass):
	## society.gd counts the hands on food by the kind of their node, so it counts afresh.
	## Static, not saved. (A tree felled to a stump is no food: it doesn't count.)
	static var food_rev := 0
	var id: int
	var kind: String: # tree, stump, bush, deer, carcass
		set(v):
			if v != kind and res == "food": food_rev += 1
			kind = v
	var res: String # wood, food
	var pos: Vector2
	var amount: float
	var max_amount: float
	var regrow: float = 0.0
	var regrow_t: float = 0.0
	var vel: Vector2 = Vector2.ZERO
	var wander_t: float = 0.0
	var bank: int = -1 # the stretch of land (D.region_at) a deer keeps to
	var from_deer: bool = false
	var dead_t: float = -1.0 # (a carcass) when the beast fell: it keeps a while, then rots away
	var sz: float = 1.0

class Structure:
	var id: int
	var type: String
	var pos: Vector2
	var built: bool = false
	var progress: float = 0.0
	var work: float = 1.0
	var paid: bool = false
	var paid_cost: Dictionary = {}
	var owner: String = "village" # "village" or "contract:<id>"
	var household: int = -1 # the person whose family paid for it and owns it (a private home; society.gd, households stage 3), -1 = the commons'
	var style: int = 1 # era look (1 hide & branch, 2 mud & thatch, 3 timber & stone)
	var reno: bool = false # being renovated to the current era's style
	var reno_progress: float = 0.0
	var upgrade: String = "" # being rebuilt into this structure type (with reno = true)
	var size: float = 0.0 # a wall piece's length (walls.gd)
	var a: Vector2 = Vector2.ZERO # a wall piece's ends (walls.gd; a == b: not a wall piece)
	var b: Vector2 = Vector2.ZERO
	var gate: bool = false # a wall piece that is a gate: it opens for its owner's people (walls.gate_open)
	var hp: float = 0.0 # a wall piece's strength: raiders hack it down (walls.at_wall), and it falls at 0
	var max_hp: float = 0.0
	var breached: bool = false # a wall piece hacked down: a gap until it is paid for and rebuilt (walls.repairs)
	var cells: Array = [] # road works: [[wear cell, road level]...] in building order (roads.gd)
	var decor: int = 0 # painted decorations, 0..3
	var graves: Array = [] # burial ground: [{name, day, lost, pos}]

class Guardian:
	var id: int
	var name: String = "Yinglong"
	var pos: Vector2
	var hp: float = 400.0
	var max_hp: float = 400.0
	var cd: float = 0.0
	var path: Array = []
	var dead: bool = false
	var t: float = 0.0

class Contract:
	var id: int
	var plan: Dictionary # the confirmed JSON blueprint
	var leader_id: int
	var crew_ids: Array = []
	var reinforcement_ids: Array = []
	var resting_ids: Array = []
	var site: Vector2
	var directive: String
	var status: String = "assembling" # assembling, executing, interrupted, defending, sheltering, done, abandoned, failed
	var steps: Array = [] # runtime copies of blueprint steps
	var step_idx: int = 0
	var wood: float = 0.0 # timber the crew has gathered for its buildings
	var stone: float = 0.0 # stone a research crew has quarried for its experiments (used up by them)
	var struct_ids: Array = []
	var slot_idx: int = 0
	var progress: float = 0.0
	var ambushed: bool = false
	var abort_reason: String = ""
	var abort_cooldowns: Dictionary = {}
	var interruptions: int = 0
	var llm_calls: int = 0
	var t: float = 0.0
	var state_t: float = 0.0
	var clear_t: float = 0.0
	var events: Array = []
	var substate: String = ""
	var kind: String = "settle" # "settle" (a frontier outpost), "research" (seek new wisdom) or "war" (raid a rival clan)
	var flags: Dictionary = {} # war: blessed, scouted, spoils
	var forecast: Dictionary = {} # the odds read at sealing (contracts.forecast): {risk, pct, reasons, words}
	var said: Dictionary = {} # field-log triggers already spoken (contract_log.json), and the clocks behind them
