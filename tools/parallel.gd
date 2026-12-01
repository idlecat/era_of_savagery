## Runs headless copies of this project's Godot side by side: the tools that play many
## independent games or tests (tools/metrics.gd, tests/test_contract.gd) hand each piece to
## its own process, `jobs` at a time.
extends RefCounted

## Runs `script` once for each list of arguments in `arg_lists` (after `--`), at most `jobs`
## at once, and calls done(index, ok, log) as each ends: ok is whether it exited with 0, log
## its output (stdout, then stderr) without the engine's banner and leak notes at exit.
static func run(script: String, arg_lists: Array, jobs: int, done: Callable) -> void:
	var base: Array = ["--headless", "--path", ProjectSettings.globalize_path("res://"), "--script", script, "--"]
	var running := {} # index -> {pid, out, err}
	var next := 0
	while next < arg_lists.size() or not running.is_empty():
		while next < arg_lists.size() and running.size() < maxi(1, jobs):
			var p := OS.execute_with_pipe(OS.get_executable_path(), base + arg_lists[next], false)
			if p.is_empty(): done.call(next, false, "could not start Godot")
			else: running[next] = {"pid": p["pid"], "stdio": p["stdio"], "stderr": p["stderr"], "out": PackedByteArray(), "err": PackedByteArray()}
			next += 1
		OS.delay_msec(20)
		for i in running.keys():
			var w: Dictionary = running[i]
			var alive := OS.is_process_running(w["pid"]) # (asked before the last read, so nothing said after it is lost)
			w["out"] += _drain(w["stdio"]) # (as it goes, so a chatty child never blocks on a full pipe)
			w["err"] += _drain(w["stderr"])
			if alive: continue
			running.erase(i)
			var code := OS.get_process_exit_code(w["pid"])
			var text: String = quiet(w["out"].get_string_from_utf8())
			var err: String = quiet(w["err"].get_string_from_utf8())
			if err != "": text += ("" if text.ends_with("\n") or text == "" else "\n") + err + "\n"
			done.call(i, code == 0, text)

## What the pipe holds now (packed arrays are passed by value, so it is returned).
static func _drain(pipe: FileAccess) -> PackedByteArray:
	var out := PackedByteArray()
	var b := pipe.get_buffer(65536)
	while not b.is_empty():
		out.append_array(b)
		b = pipe.get_buffer(65536)
	return out

## Output without the engine's banner and its leak notes at exit (and the "at:" lines under them).
static func quiet(text: String) -> String:
	var out: Array = []
	var skip_at := false
	for line in text.split("\n"):
		if skip_at and line.strip_edges().begins_with("at:"): continue
		if line.begins_with("Godot Engine v"): continue
		skip_at = "leaked at exit" in line or "still in use at exit" in line
		if not skip_at: out.append(line)
	return "\n".join(out)

## The default number of processes at once: the machine's cores.
static func default_jobs() -> int:
	return OS.get_processor_count()
