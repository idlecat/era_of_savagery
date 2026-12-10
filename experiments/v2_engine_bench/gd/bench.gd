## The same kernel as ../bench.rs in GDScript. Godot ints are 64-bit and wrap on
## overflow; a logical shift right is an arithmetic shift and a mask.
## Godot --headless --path experiments/v2_engine_bench/gd --script res://bench.gd -- [nodes] [draws]
extends SceneTree

const SEED := 42
const GOLDEN := -7046029254386353131      # 0x9E3779B97F4A7C15 as int64
const M1 := -4658895280553007687          # 0xBF58476D1CE4E5B9
const M2 := -7723592293110705685          # 0x94D049BB133111EB


static func srl(z: int, s: int) -> int:
	return (z >> s) & ((1 << (64 - s)) - 1)


static func splitmix(z: int) -> int:
	z += GOLDEN
	z = (z ^ srl(z, 30)) * M1
	z = (z ^ srl(z, 27)) * M2
	return z ^ srl(z, 31)


static func binomial(n: int, p: float, u: float) -> int:
	var q := 1.0 - p
	var pk := 1.0
	for _j in n:
		pk *= q
	var r := p / q
	var acc := pk
	var k := 0
	while u >= acc and k < n:
		pk = pk * float(n - k) / float(k + 1) * r
		k += 1
		acc += pk
	return k


static func node(nd: int, draws: int) -> int:
	var s := 0
	for i in draws:
		var h := splitmix(((nd << 32) ^ i) ^ SEED)
		var h2 := splitmix(h)
		var u := float(srl(h, 11)) * (1.0 / 9007199254740992.0)
		# h2 % 60 on the unsigned value: split off the top bit
		var hm := (srl(h2, 1) % 30) * 2 + (h2 & 1)
		var n := 1 + (hm % 60)
		var p := 0.002 + 0.05 * float(i % 7) / 7.0
		s += binomial(n, p, u) * (i % 13 + 1)
	return s


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var nodes := int(args[0]) if args.size() > 0 else 20
	var draws := int(args[1]) if args.size() > 1 else 1000
	var t0 := Time.get_ticks_usec()
	var s := 0
	for nd in nodes:
		s += node(nd, draws)
	var dt := (Time.get_ticks_usec() - t0) / 1e6
	print("gdscript draws=%d checksum=%d secs=%.3f ns/draw=%.1f" % [nodes * draws, s, dt, dt * 1e9 / (nodes * draws)])
	quit()
