## The bonds' pair search as a kernel (docs/turn_model.md): for each working person, the
## first `limit` working people within `r` with a higher id, found in the order of the sim's
## people grid (cells x then y, each cell's people in units order), as life.gd's
## `_partners()` finds them one at a time. Run by turn.gd on worker threads: static,
## reading only its ctx, returning its own output.
extends RefCounted

## For workers [lo, hi): their partners as indices into the packed people, `limit` slots
## per worker, -1 where there are fewer.
## ctx: "wpos" PackedVector2Array and "wid" PackedInt64Array (the workers); "pos",
## "id" PackedInt64Array and "ok" PackedByteArray (the people of the grid, cell by cell: 1 =
## living and working); "start" PackedInt32Array (w*h+1: where each cell's people begin);
## "gx0"/"gy0"/"w"/"h" (the grid's cells); "cell" float (the grid's cell size); "r" float;
## "limit" int.
static func partners(ctx: Dictionary, lo: int, hi: int) -> PackedInt32Array:
	var wpos: PackedVector2Array = ctx["wpos"]
	var wid: PackedInt64Array = ctx["wid"]
	var pos: PackedVector2Array = ctx["pos"]
	var ids: PackedInt64Array = ctx["id"]
	var ok: PackedByteArray = ctx["ok"]
	var start: PackedInt32Array = ctx["start"]
	var gx0: int = ctx["gx0"]
	var gy0: int = ctx["gy0"]
	var w: int = ctx["w"]
	var h: int = ctx["h"]
	var cell: float = ctx["cell"]
	var r: float = ctx["r"]
	var limit: int = ctx["limit"]
	var r2 := r * r
	var out := PackedInt32Array()
	out.resize((hi - lo) * limit)
	out.fill(-1)
	for i in range(lo, hi):
		var p := wpos[i]
		var aid := wid[i]
		var base := (i - lo) * limit
		var n := 0
		var x0 := floori((p.x - r) / cell)
		var x1 := floori((p.x + r) / cell)
		var y0 := floori((p.y - r) / cell)
		var y1 := floori((p.y + r) / cell)
		for x in range(x0, x1 + 1):
			if n >= limit: break
			var cx := x - gx0
			if cx < 0 or cx >= w: continue
			for y in range(y0, y1 + 1):
				if n >= limit: break
				var cy := y - gy0
				if cy < 0 or cy >= h: continue
				var k := cy * w + cx
				for q in range(start[k], start[k + 1]):
					if ok[q] == 0 or ids[q] <= aid or pos[q].distance_squared_to(p) > r2: continue
					out[base + n] = q
					n += 1
					if n >= limit: break
	return out
