## The turn's parallel phases (docs/turn_model.md §4.1): runs a kernel, a static function
## `f(ctx: Dictionary, lo: int, hi: int) -> Variant`, over the people in fixed chunks of
## CHUNK, on the main thread and on persistent worker threads, and returns the chunks'
## outputs in chunk order. A kernel reads only `ctx` (packed arrays and plain numbers made
## for it) and returns its own output: it never touches the sim, `E.Unit` or a config
## dictionary (§1.1: a shared object read from several threads collapses), and it never
## writes into a shared packed array (a packed array is a value: the write would land in a
## copy). Which thread ran a chunk changes nothing, so the game is the same for any count.
##
## What the threads share, and why it is safe (keep it so):
## - The chunks' outputs: one plain Array (`_cache_out`), sized before a phase starts, each
##   slot written by exactly one thread (its chunk's). Never resize, append to or erase from
##   it during a phase, and never use a Dictionary for it: those move memory another thread
##   may be writing into.
## - What a worker needs is set before it is woken and not changed until all are done
##   (`_cache_job`, `_cache_ctx`, `_cache_n`, `_cache_active`); each worker is handed its own
##   semaphore when it starts (not read from an array the main thread is growing: that
##   raced, and crashed).
## - A worker must return from its chunks: the main thread waits for every woken worker with
##   no timeout. A GDScript error inside a kernel stops that call and leaves its chunk's
##   output null (it doesn't throw), so the worker still reports done; a kernel that loops
##   forever would freeze the game, not fail a test.
##
## Threads: `threads()` workers in all, the main thread being one of them. The default is
## 1 in a debug build (the editor binary runs GDScript calls one at a time, §1.1: threads
## bring nothing there) and the cores less two in a release build; `--threads=N` on the
## command line (main.gd: `default_threads`) or `set_threads()` overrides it. Workers start
## at the first phase that needs them and stop in `stop()` (sim.dispose()).
##
## Not saved: every var is a `_cache…` (save_game.gd), a thread count belongs to the
## machine, not the game.
extends RefCounted

const CHUNK := 64
## The least work, in microseconds on one thread, worth handing to one more thread: waking
## cores costs more than it gains below it (measured in a release build at 300 people: a
## 0.08 ms phase on 8 threads made the whole tick 0.5 ms slower, the cores woken each tick).
const MIN_US_PER_THREAD := 150.0

## The thread count for new sims: -1 = the build's default (above). main.gd sets it from
## `--threads=N`.
static var default_threads := -1

var sim
var _cache_threads := 0 # 0 = not decided yet (the default, on first use)
var _cache_workers: Array = [] # Thread, one per worker past the main thread
var _cache_start: Array = [] # Semaphore, one per worker: the main thread posts it to start a phase
var _cache_done: Semaphore = null # each worker posts it once at the end of a phase
var _cache_quit := false
var _cache_job: Callable
var _cache_ctx: Dictionary = {}
var _cache_n := 0
var _cache_out: Array = []
## Microseconds spent in run() so far, and the phases run (tools/bench.gd reports them).
var _cache_us := 0
var _cache_runs := 0
var _cache_active := 1 # the threads this phase runs on (the main thread counted)
var _cache_cost := {} # a kernel -> its measured microseconds per person on one thread
var _cache_force := false # every phase on every thread, worth it or not (set_threads(n, true): tests)

## How many threads a phase runs on (the main thread counted).
func threads() -> int:
	if _cache_threads <= 0: _cache_threads = auto_threads() if default_threads <= 0 else default_threads
	return _cache_threads

## The build's default: 1 in a debug build, else the cores less two (the main thread
## and the renderer need theirs), at least 1.
static func auto_threads() -> int:
	if OS.is_debug_build(): return 1
	return maxi(1, OS.get_processor_count() - 2)

## Run phases on up to `n` threads from now on (1: all on the main thread); `force`: on all
## `n` (as many as there are chunks), however little work a phase has (tests: the threads
## really run). Stops the workers of the old count; the next phase starts those it needs.
func set_threads(n: int, force := false) -> void:
	n = clampi(n, 1, 64)
	_cache_force = force
	if n == threads(): return
	stop()
	_cache_threads = n

## Run `job` over `n` people: returns an Array with one output per chunk, in chunk order.
## It is spread over as many threads as its work is worth (`spread()`), at most threads().
func run(job: Callable, ctx: Dictionary, n: int) -> Array:
	var t0 := Time.get_ticks_usec()
	var t := spread(job, n)
	if t > 1:
		_start_workers()
		t = mini(t, 1 + _cache_workers.size())
	var out := _run(job, ctx, n, t)
	var us := Time.get_ticks_usec() - t0
	if sim and sim._cache_parts_on: sim.part("  of all: kernel phases (%d threads)" % t, us)
	_cache_us += us
	_cache_runs += 1
	if n > 0: # (what a person costs on one thread, smoothed: on t threads the phase took about 1/t of it)
		var per := float(us) * t / n
		_cache_cost[job] = per if not _cache_cost.has(job) else _cache_cost[job] * 0.9 + per * 0.1
	return out

## The threads a phase of `job` over `n` people is worth: one per MIN_US_PER_THREAD of its
## measured work on one thread, at most threads() and the chunks. The first run of a
## kernel is on one thread (nothing measured yet). The outputs are the same whatever the
## count, so this choice, made from the clock, cannot change the game.
func spread(job: Callable, n: int) -> int:
	var chunks := ceili(float(n) / CHUNK)
	if _cache_force: return mini(threads(), chunks)
	var est: float = float(_cache_cost.get(job, 0.0)) * n
	return clampi(floori(est / MIN_US_PER_THREAD), 1, mini(threads(), chunks))

func _run(job: Callable, ctx: Dictionary, n: int, t: int) -> Array:
	var chunks := ceili(float(n) / CHUNK)
	_cache_out = []
	_cache_out.resize(chunks)
	if t <= 1:
		for c in chunks: _cache_out[c] = job.call(ctx, c * CHUNK, mini(n, (c + 1) * CHUNK))
		return _take()
	_cache_job = job
	_cache_ctx = ctx
	_cache_n = n
	_cache_active = t
	for w in t - 1: _cache_start[w].post() # (only the workers this phase needs wake)
	_chunks_of(0) # the main thread is worker 0
	for w in t - 1: _cache_done.wait()
	_cache_job = Callable()
	_cache_ctx = {}
	return _take()

func _take() -> Array:
	var out := _cache_out
	_cache_out = []
	return out

## Worker `w`'s chunks: w, w + T, w + 2T... for the T threads of this phase (assigned, not
## taken: no shared counter).
func _chunks_of(w: int) -> void:
	var t := _cache_active
	var chunks := _cache_out.size()
	var c := w
	while c < chunks:
		_cache_out[c] = _cache_job.call(_cache_ctx, c * CHUNK, mini(_cache_n, (c + 1) * CHUNK))
		c += t

func _start_workers() -> void:
	if _cache_workers.size() == threads() - 1: return
	stop()
	_cache_quit = false
	_cache_done = Semaphore.new()
	# Every semaphore is made before any worker starts, and each worker is handed its own:
	# a worker that read it from _cache_start while the main thread was still appending to it
	# could read it from memory the append had just moved (a crash, seen once in ~30 runs).
	for w in threads() - 1: _cache_start.append(Semaphore.new())
	for w in threads() - 1:
		var th := Thread.new()
		if th.start(_work.bind(w + 1, _cache_start[w])) != OK:
			_cache_threads = 1 + _cache_workers.size()
			_cache_start.resize(_cache_workers.size())
			break
		_cache_workers.append(th)

func _work(w: int, sem: Semaphore) -> void:
	while true:
		sem.wait()
		if _cache_quit: return
		_chunks_of(w)
		_cache_done.post()

## Stop the workers (they are started again by the next phase that needs them).
func stop() -> void:
	if _cache_workers.is_empty(): return
	_cache_quit = true
	for s in _cache_start: s.post()
	for th in _cache_workers: th.wait_to_finish()
	_cache_workers = []
	_cache_start = []
	_cache_done = null
	_cache_quit = false
