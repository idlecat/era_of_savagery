# V2: what the core runs in

Status: options for a decision before build step 1 ([OVERALL_DESIGN.md](OVERALL_DESIGN.md) §12.2). The design is engine-independent, and step 0 ran in Python. The game is Godot 4.7 and GDScript. This note weighs where v2's deterministic core (scheduler, step engine, ledger, reconstruction, sampling, state store: OD §2) should live, with measurements from this machine.

## What the core must do

- **Step a large world fast.** OD §5.5: a step costs nodes × cells × compositions × rules, never population. The scale target is 5,000 nodes and 5 million people (OD §6.2's sizing). Its hot loop is keyed integer draws: about a thousand per node per season, so **5 million draws a season** before rules, splits and household events. Those plausibly add 3–10× more.
- **A proposed speed target, now budgeted in [OD §13](OVERALL_DESIGN.md#13-resource-budgets-and-architecture-decisions).** A fast clock of about one season a second on a 4–8-core machine, so a century takes seven minutes. OD §13 separates this kernel measurement from assumed whole-step costs and adds RAM, disk and save-throughput budgets. Headless runs for the gates (hundreds to thousands of paired seeds) on small worlds.
- **Be bit-for-bit deterministic** for a seed, rule set and command log, whatever the thread count (OD §1.2). A save made on macOS must replay the same on Windows. That needs integer state (it is) and draws whose floating point is the same everywhere.
- **Serve one command and query surface** (OD §8) to the Godot UI, an LLM game master and the tests.
- **Keep the game shippable** as Godot exports for macOS and Windows (`tools/build.sh`, `tools/release.sh`).

## Measured: the draw kernel in four runtimes

`experiments/v2_engine_bench/` has the same kernel in each runtime: a splitmix64 keyed hash, then an inverse-CDF binomial (n ≤ 60, p ≤ 5%) using only + − × ÷. All four print the same checksum: the same draws to the bit across Rust, Python, numpy and GDScript. Measured on an M1 Pro (10 cores) in the Godot 4.7 editor binary:

| Runtime | ns per draw | 5M draws (one season's kernel) | With 3–10× for the rest of the step |
|---|---|---|---|
| GDScript (editor binary; release ~1.3× faster) | 2,000 | 10 s | 30–100 s a season |
| Python, pure | 1,900 | 9.5 s | 30–95 s |
| numpy, vectorized over a node's draws | 140–250 | 0.7–1.2 s | 2–12 s, if everything vectorizes (it doesn't, below) |
| Rust, 1 thread | 55 | 0.28 s | 0.8–2.8 s |
| Rust, 8 threads | 6.7 | 0.034 s | 0.1–0.35 s |

- **GDScript is about 37× slower than one Rust thread, and 300× slower than eight.** At 5 million people that is a season in 30–100 seconds against the assumed one second. GDScript threads scale only in release builds (CLAUDE.md, turn_model §1.1), and even ideal scaling leaves it an order of magnitude short.
- **Every runtime is fast enough for the experiment world.** At four settlements (step 4's decision point) a season is a few thousand draws, under 10 ms anywhere. Speed decides only steps 5 and later.
- **numpy is fast only for the regular parts.** The draws vectorize. Minimal clamps, chain walks, departure-table resolution and pooled matching are branchy, per-claim code, which runs at Python speed.

## Determinism across platforms: a constraint on every option

The kernel agrees across four runtimes because it uses only IEEE-exact operations. Step 0's harness uses `math.lgamma` and `math.exp`, and the design's hazard-timed splits need `exp` (OD §5.1). Those come from each platform's math library, which differs between macOS and Windows in the last bits. A draw that lands on a CDF boundary then differs, and a replayed save diverges.

So whichever runtime is chosen:
- keep state in integers (already the case);
- write the core's own `exp`, `log` and `lgamma` from + − × ÷ and `sqrt` (a fixed polynomial or table), or use integer-only draws;
- add a cross-platform replay fingerprint to CI, like `tools/replay.gd`'s, on both macOS and Windows.

This costs little if decided now and a lot if found after saves exist.

## The options

**A. Everything in GDScript.**
- For: one language, and the existing conventions, tests, save system, CI and release path.
- Against: 2 orders of magnitude short at world scale. No 64-bit unsigned arithmetic (workable: the bench's hash takes masks). Threads scale only in release builds.
- Verdict: fine through step 4; fails step 5.

**B. A Rust core as a library, with a GDExtension binding for the game** (godot-rust's `gdext`).
- For:
  - native speed, with threads that scale;
  - wrapping 64-bit integers;
  - runs inside the game process, so a map view can read thousands of node summaries a frame without copying across a process boundary.
  - The same crate also builds a command-line runner, so experiments, gates and CI run headless without Godot.
  - Rust and cargo are already installed here.
- Against:
  - Two languages.
  - A native library per platform, built for macOS (arm64 and x86_64) and Windows: a CI job or a cross toolchain.
  - Debugging across the boundary.
  - `gdext` is a community binding; whether it supports 4.7 must be checked before relying on it. GDExtensions built against an older 4.x API are meant to load in later 4.x releases.
- Verdict: the fastest option that keeps one process and one shipped game.

**C. A Rust core as a separate process; Godot and the game master are clients** (JSON over a pipe or socket, an MCP server for an LLM).
- For:
  - The core is engine-independent in fact, not just on paper.
  - The LLM game master talks to it directly, through the same surface the UI uses, which is the CLAUDE.md principle taken literally.
  - A crash in one side doesn't take down the other.
  - Headless runs never need Godot.
- Against:
  - Every per-frame read crosses a process boundary, so the UI must read published snapshots, not live queries.
  - Two executables to ship, sign and notarize, plus process start-up and shutdown on both platforms.
- Verdict: the cleanest boundary; more moving parts to ship.

**D. Python with numpy, Godot as client** (C's shape, in Python).
- For: continuity with step 0. The mechanisms and 66 counterexample tests exist, and it is the fastest to iterate on.
- Against:
  - Branchy code runs at Python speed.
  - The GIL leaves only multiprocessing for parallel nodes.
  - Bundling an interpreter with a game is awkward on both platforms.
- Verdict: right for research (step 1's reference model, the gates); wrong for the shipping core.

**E. C# (Godot .NET).**
- For: much faster than GDScript (typically within a few times of native) inside the engine, and a mature binding.
- Against:
  - A different Godot editor build and export templates for the whole project.
  - .NET isn't installed here.
  - Its float determinism across platforms needs the same care as B.
- Verdict: no advantage over B for this core, at a bigger change to the project.

## Recommendation

1. **Write the core in Rust as a plain library crate with no engine dependency, and give it a command-line runner first.** Steps 1–4 (rule set, books, ledger, the experiment) need only the runner, and the experiment's gates run there across many seeds and cores.
2. **Keep Python as the reference and test oracle.** Step 0's tests stay as the counterexample suite. Each mechanism ported to Rust is checked against the Python one on the same keys, bit for bit where only + − × ÷ is used. The step-1 reference model can be written in Python first if that is quicker, since it only has to run small worlds.
3. **Defer the binding until step 6 (the player layer)**, and choose then between B (a GDExtension) and C (a separate process). That choice depends on how much the UI reads per frame, which isn't known yet. The command and query API (OD §8) is the same in both, so nothing before step 6 depends on it. If an LLM game master is to drive v2 headless earlier, C's runner can start as a thin JSON-over-stdin wrapper around the same crate.
4. **Fix determinism now:** the core's own `exp`, `log` and `lgamma`, integer state, and a cross-platform replay check in CI from the first commit of the crate.
5. **Leave v1 alone.** The GDScript game stays as it is. Its art, rendering and UI code are what v2's player layer and constrained daily view (OD §9) would reuse. Its free-running daily simulation isn't, because OD §9 forbids a daily view with dynamics of its own.

## Decisions for you

1. **Rust, or stay in GDScript through step 4 and decide at step 5?** Staying postpones the cost of two languages. But steps 2–4 would then be written twice, and the gates would run slowly in Godot. I recommend Rust now.
2. **Inside the game process (B) or beside it (C)?** It can wait until step 6, as above. Say so if the LLM game master should talk to the core directly before then.
3. **The speed target.** One season a second at 5 million people is my assumption, not a requirement in the docs. A slower clock, or a smaller target world, changes how much any of this matters.
4. **Where the crate lives:** in this repository (for example `v2/core/`) or in a repository of its own. In this repository it shares CI and history with the game.
