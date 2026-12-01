## Kernels of a person's needs (docs/turn_model.md step 1), run by turn.gd on worker
## threads: static, reading only their ctx, returning their own output.
extends RefCounted

## Who stands within a fire's warmth, by place alone: for people [lo, hi), 1 if a
## warming building's reach covers them, else 0. The half of `sim.near_warmth()` that is
## geometry; the sim adds the rest (indoors, the fires out of fuel) on the main thread.
## The same float operations as near_warmth(), so the same answer to the last bit.
## ctx: "pos" PackedVector2Array (the people), "cell" float, "x0"/"y0"/"w"/"h" the grid of
## cells (ints), "start" PackedInt32Array (w*h+1: where each cell's fires begin in
## "items"), "items" PackedInt32Array (fire indices), "fire" PackedVector2Array,
## "reach" PackedFloat64Array (how far each fire warms).
static func warmth(ctx: Dictionary, lo: int, hi: int) -> PackedByteArray:
	var pos: PackedVector2Array = ctx["pos"]
	var cell: float = ctx["cell"]
	var x0: int = ctx["x0"]
	var y0: int = ctx["y0"]
	var w: int = ctx["w"]
	var h: int = ctx["h"]
	var start: PackedInt32Array = ctx["start"]
	var items: PackedInt32Array = ctx["items"]
	var fire: PackedVector2Array = ctx["fire"]
	var reach: PackedFloat64Array = ctx["reach"]
	var out := PackedByteArray()
	out.resize(hi - lo)
	for i in range(lo, hi):
		var p := pos[i]
		var cx := floori(p.x / cell) - x0
		var cy := floori(p.y / cell) - y0
		if cx < 0 or cy < 0 or cx >= w or cy >= h: continue
		var k := cy * w + cx
		for q in range(start[k], start[k + 1]):
			var f := items[q]
			var th := reach[f]
			if th > 0.0 and fire[f].distance_squared_to(p) < th * th:
				out[i - lo] = 1
				break
	return out
