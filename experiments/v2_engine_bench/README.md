# V2 engine bench

The step's hot loop (a keyed hash and an inverse-CDF binomial) in four runtimes, for [ENGINE_OPTIONS.md](../../docs/v2/ENGINE_OPTIONS.md). Every version uses only + − × ÷ and prints the same checksum for the same sizes.

```sh
cd experiments/v2_engine_bench
rustc -O bench.rs -o build/bench && ./build/bench 5000 1000 1 && ./build/bench 5000 1000 8   # nodes, draws per node, threads
python3 bench.py 200 1000                                                                    # pure Python and numpy
/Applications/Godot.app/Contents/MacOS/Godot --headless --path gd --script res://bench.gd -- 200 1000
```
